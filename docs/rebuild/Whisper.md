# Whisper tiny.en inference experiment

12 December 2026 · Apple M2 · 8 GiB · macOS 27.2.1 · arm64

Keep the installed Apple model as the default for this build. Whisper tiny.en with Metal had a lower warm median on these three clips but made the same word error on each US English repetition. Its first Metal initialisation took nearly 13 seconds. A subsequent process initialised much faster. Further testing should include natural speakers, energy, accents, long recordings, language coverage and realistic model lifetimes before adding another engine. No Whisper library or weights are part of the app.

## Results

| Implementation | Prepare ms | First decode ms | Warm median / p95 ms | Warm WER | Terms present | User / system CPU s | Peak process RSS bytes |
|---|---:|---:|---:|---:|---:|---:|---:|
| [Legacy Apple](Baseline.md) | 15.26 | 737.01 | 110.19 / 139.46 | 0/224 | 63/63 | 0.13 / 0.08 | 19,496,960 |
| [Rebuild Apple Balanced](Voice.md) | Included | 889.82 | 129.04 / 169.84 | 0/224 | 63/63 | 0.28 / 0.12 | 19,529,728 |
| tiny.en Metal, first process | 12,950.90 | 1,188.77 | 91.20 / 176.61 | 7/224 | 63/63 | 0.66 / 0.32 | 178,995,200 |
| tiny.en CPU with BLAS | 340.98 | 328.97 | 385.64 / 579.00 | 7/224 | 63/63 | 23.36 / 1.35 | 237,289,472 |
| tiny.en Metal, second process | 482.49 | 147.17 | 96.22 / 107.63 | 7/224 | 63/63 | 0.74 / 0.31 | 233,472,000 |

Each run used the same local WAV files as the Apple trials, one initial British clip, then seven cycles of British, American and noisy British speech. The noisy clip contains seeded white noise at nominal +12 dB SNR. These are 32 word positions repeated seven times. Whisper's 3.125% word error rate arose from a single edit per American clip. All nine chosen terms per cycle survived, including “not”. Word error counts use Levenshtein distance on lowercase English letter runs. Apple’s scorer accepts Unicode letters. The experiment does not check punctuation or commitment fidelity.

The Whisper harness preloads float PCM and retains a single recogniser across 22 calls, disabling previous-text context. The measured interval covers full-file recognition and segment extraction. Preparation includes model loading and backend initialisation. Stderr confirmed MTL0 on Apple M2 for both Metal runs, and GPU disabled with BLAS for the CPU run. The first Metal run observed embedded library loading. Cache state, thermal conditions and other processes were uncontrolled. The second Metal process followed CPU. No attempt was made to purge OS caches. CPU and peak RSS describe the harness process via macOS time, excluding separate Apple speech services, compiler services and power use. The Apple rebuild times include analyser setup and streamed PCM conversion. Neither pipeline includes live capture, formatting or delivery here. These measurements cannot establish the product's latency gate.

## Pinned material and rights

- [whisper.cpp v1.9.6](https://github.com/ggml-org/whisper.cpp/tree/96ec4d9823e9d0211944172da35f9f29134af990) used the [MIT-licensed library](https://github.com/ggml-org/whisper.cpp/blob/96ec4d9823e9d0211944172da35f9f29134af990/LICENSE), with Accelerate and embedded Metal enabled.
- [The converted model card](https://huggingface.co/ggerganov/whisper.cpp/tree/5359861c739e955e79d9a303bcbc70fb988958b1) identifies MIT terms. See also [OpenAI’s model licence](https://github.com/openai/whisper/blob/main/LICENSE). Retain the copyright and permission notices if shipping covered material, review the specific conversion and dependency inventory again at release and retain provenance. Research here does not grant additional rights.
- Verified the 77,704,715-byte model against [hosted LFS metadata](https://huggingface.co/ggerganov/whisper.cpp/blob/5359861c739e955e79d9a303bcbc70fb988958b1/ggml-tiny.en.bin) with SHA-256 and against the [card’s SHA-1](https://huggingface.co/ggerganov/whisper.cpp/blob/5359861c739e955e79d9a303bcbc70fb988958b1/README.md). Both matched. These are integrity checks against the publisher, without independent signature verification.

## Reproduce outside the app

Start from the repository root with Apple Command Line Tools and Python 3.13. Set FIXTURES to the absolute path of the same generated corpus used in the Apple trials. For a new corpus run the three Apple comparisons against the newly generated files too. The following commands download source, isolated build tools and the pinned model. Recognition runs locally.

```sh
set -eu
ROOT="$PWD"
cd "$(mktemp -d)"
if [ -z "${FIXTURES:-}" ]; then
  mkdir fixtures
  FIXTURES="$PWD/fixtures"
  (cd fixtures && sh "$ROOT/docs/rebuild/bench/fixture.sh")
fi
python3 -m pip install --target tools --no-cache-dir --no-deps --disable-pip-version-check --only-binary=:all: cmake==3.31.6 ninja==1.11.1.4
git clone --depth 1 -b v1.9.6 https://github.com/ggml-org/whisper.cpp.git source
test "$(git -C source rev-parse HEAD)" = 96ec4d9823e9d0211944172da35f9f29134af990
curl -LsSf --retry 2 'https://huggingface.co/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1/ggml-tiny.en.bin' -o tiny.en.bin
echo '921e4cf8686fdd993dcd081a5da5b6c365bfde1162e72b08d75ac75289920b1f  tiny.en.bin' | shasum -a 256 -c -
echo 'c78c86eb1a8faa21b369bcd33207cc90d64ae9df  tiny.en.bin' | shasum -a 1 -c -
export PYTHONPATH="$PWD/tools"
export PATH="$PWD/tools/bin:$PATH"
cmake -G Ninja -S source -B build -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=ON -DGGML_METAL=ON -DGGML_METAL_EMBED_LIBRARY=ON -DGGML_ACCELERATE=ON -DWHISPER_BUILD_EXAMPLES=OFF -DWHISPER_BUILD_TESTS=OFF
cmake --build build --target whisper --parallel 4
cat > whisper-bench.cpp <<'CPP'
#include <whisper.h>
#include <chrono>
#include <algorithm>
#include <fstream>
#include <iostream>
#include <iterator>
#include <regex>
#include <numeric>
#include <vector>
using namespace std;
using Clock = chrono::steady_clock;
using Words = vector<string>;
double ms(Clock::time_point t) { return chrono::duration<double, milli>(Clock::now() - t).count(); }
Words words(string s) {
    transform(s.begin(), s.end(), s.begin(), [](unsigned char c){ return tolower(c); });
    regex re("[a-z]+");
    Words result;
    for (sregex_iterator it(s.begin(),s.end(),re), end; it!=end; ++it) result.push_back(it->str());
    return result;
}
int distance(const Words &expected, const Words &heard) {
    vector<int> a(heard.size()+1);
    iota(a.begin(),a.end(),0);
    for (auto &word : expected) {
        vector<int> b{a[0]+1};
        for(size_t j=0; j<heard.size(); j++)
            b.push_back(min({a[j+1]+1, b[j]+1, a[j]+(word!=heard[j])}));
        swap(a,b);
    }
    return a.back();
}
int main(int argc, char **argv) {
    vector<vector<float>> audio;
    for (auto name : {"britain.f32","america.f32","noisy.f32"}) {
        ifstream f(name, ios::binary | ios::ate);
        if (!f || f.tellg()<=0) return 1;
        audio.emplace_back(size_t(f.tellg()) / sizeof(float));
        auto &samples = audio.back();
        f.seekg(0);
        if (!f.read(reinterpret_cast<char *>(samples.data()), samples.size()*sizeof(float))) return 2;
    }
    Words reference[] = {words("please ask fiona to send the blue folder to bristol on friday"),
        words("do not cancel the meeting with martin in boston tomorrow"),
        words("olivia will bring the annual report to london on monday")};
    Words targets[] = {words("fiona bristol friday"), words("not martin boston"), words("olivia london monday")};
    auto params = whisper_context_default_params();
    params.use_gpu = argc==1;
    auto t = Clock::now();
    auto ctx = whisper_init_from_file_with_params("tiny.en.bin",params);
    if (!ctx) return 3;
    cout << "prepare-ms " << ms(t) << endl;
    auto p = whisper_full_default_params(WHISPER_SAMPLING_GREEDY);
    p.n_threads=4; p.language="en"; p.no_context=true; p.no_timestamps=true;
    p.print_progress=false; p.print_timestamps=false; p.print_realtime=false;
    p.greedy.best_of=1; p.temperature_inc=0;
    int errors=0,hits=0,n=0;
    vector<double> timings;
    for(int i=0; i<=21; i++){
        int j=max(0,i-1)%3;
        t=Clock::now();
        if(whisper_full(ctx,p,audio[j].data(),int(audio[j].size()))) return 4;
        string text;
        for(int s=0; s<whisper_full_n_segments(ctx); s++) text+=whisper_full_get_segment_text(ctx,s);
        auto elapsed=ms(t);
        auto heard=words(text);
        int d=distance(reference[j],heard), found=0;
        for(auto &term:targets[j]) found+=find(heard.begin(), heard.end(),term)!=heard.end();
        cout << i << " " << j << " " << elapsed << " " << d << " " << found << endl;
        if(i){ errors+=d; hits+=found; n+=reference[j].size(); timings.push_back(elapsed); }
    }
    sort(timings.begin(),timings.end());
    cout<<"median-ms "<<timings[10]<<" p95-ms "<<timings[19]<<" errors "<<errors<<"/"<<n<<" terms "<<hits<<"/63"<<endl;
    whisper_free(ctx);
}
CPP
python3 - "$FIXTURES" <<'PY'
import array, pathlib, sys, wave
for name in ("britain","america","noisy"):
    with wave.open(str(pathlib.Path(sys.argv[1]) / (name + ".wav"))) as f:
        assert (f.getnchannels(),f.getsampwidth(),f.getframerate()) == (1,2,16000)
        pcm = array.array("h", f.readframes(f.getnframes()))
    pathlib.Path(name + ".f32").write_bytes(array.array("f", (x/32768 for x in pcm)).tobytes())
PY
clang++ -std=c++17 -O3 -Isource/include -Isource/ggml/include whisper-bench.cpp -Lbuild/bin -lwhisper -Wl,-rpath,"$PWD/build/bin" -o runner
/usr/bin/time -l ./runner >metal.txt 2>metal.log
/usr/bin/time -l ./runner cpu >cpu.txt 2>cpu.log
/usr/bin/time -l ./runner >metal2.txt 2>metal2.log
for name in metal cpu metal2; do
  head -2 "$name.txt"
  tail -1 "$name.txt"
  grep -E 'use gpu|MTL0 backend|BLAS backend|real |resident' "$name.log"
done
```

Each decode row reports run index, fixture index, milliseconds, word edit distance and retained term count. The harness emits only aggregate counts and timings for synthetic inputs.
