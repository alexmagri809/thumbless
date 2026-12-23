"""Word error rate of Whisper models on accented, fast, slangy and technical speech (macOS voices).
Usage: speech_eval.py MODEL [words]   needs macOS `say` and whisperkit-cli. "words" adds the app's word list."""
import re, subprocess, sys, tempfile, pathlib, time

LINES = {}
LINES["listed"] = [   # tech names and slang that are in the app's word list
    "Yo, I'm gonna push the fix to GitHub tonight, then we'll ship it on TestFlight.",
    "Can you spin up a Postgres database on Supabase and hook it up to the Next.js app?",
    "Nah, that's lowkey fire, but the API keeps throwing a 500 error, no cap.",
    "The OBS stream dropped frames because the SRT bitrate was way too high.",
    "Ask Claude to refactor the Swift code and open a pull request.",
    "Hit me up on Slack if the Kubernetes cluster goes down, I'm finna grab lunch.",
    "We're gonna need three SDI cables, a Blackmagic switcher and an NDI feed for the LED wall.",
]
LINES["unlisted"] = [   # tech words that are not in it
    "The Terraform plan failed because the Redis cache timed out after the webhook retried.",
    "My GraphQL resolver is throwing a null pointer, so I rolled back the canary deploy.",
    "Bump the bandwidth on the router, then reboot the firewall and check the latency.",
]
LINES["everyday"] = [   # nothing technical: the word list must not leak in
    "Can you grab some milk and eggs on the way home, and maybe a loaf of bread?",
    "I'll be about ten minutes late because the traffic on the bridge is awful.",
    "Mom's birthday is on Saturday, so let's book the restaurant before it fills up.",
]
VOICES = ["Daniel", "Rishi", "Moira", "Karen", "Tessa", "Samantha"]

def words(s): return re.sub(r"[^a-z0-9' ]", "", s.lower().replace("next.js", "nextjs").replace("-", " ")).split()

def errors(ref, hyp):
    row = list(range(len(hyp) + 1))
    for i, r in enumerate(ref, 1):
        prev, row[0] = row[0], i
        for j, h in enumerate(hyp, 1):
            prev, row[j] = row[j], min(row[j] + 1, row[j - 1] + 1, prev + (r != h))
    return row[-1]

model, prompt = sys.argv[1], ""
if sys.argv[2:] == ["words"]:
    swift = pathlib.Path(__file__).parent.parent.joinpath("Shared/Prefs.swift").read_text()
    prompt = re.sub(r"\s*\\?\n\s*", " ", re.search(r'vocabulary = """(.*?)"""', swift, re.S)[1]).strip()
    print("Word list:", prompt)
have = subprocess.run(["say", "-v", "?"], capture_output=True, text=True).stdout
voices = [v for v in VOICES if re.search(rf"^{v}\s", have, re.M)]
tmp = pathlib.Path(tempfile.mkdtemp())
clips = []
for i, (group, line) in enumerate((g, l) for g, ls in LINES.items() for l in ls):
    for j, v in enumerate(voices):
        if (i + j) % 2: continue          # half the grid keeps this near a minute or two per model
        rate = 290 if j % 4 < 2 else 200  # 290 words a minute is very fast speech
        f = tmp / f"{i}-{v}.wav"
        subprocess.run(["say", "-v", v, "-r", str(rate), "-o", f, "--data-format=LEI16@16000", line], check=True)
        clips.append((f, v, rate, group, line))
bad, total = dict.fromkeys(LINES, 0), dict.fromkeys(LINES, 0)
start = time.time()
for f, v, rate, group, line in clips:
    cmd = ["whisperkit-cli", "transcribe", "--model", model, "--audio-path", str(f), "--language", "en",
           "--without-timestamps", "--skip-special-tokens",
           "--audio-encoder-compute-units", "cpuOnly", "--text-decoder-compute-units", "cpuOnly"]
    if prompt: cmd += ["--prompt", prompt]
    r = subprocess.run(cmd, capture_output=True, text=True)
    out = " ".join(l for l in r.stdout.splitlines() if l.strip() and not l.startswith("Transcription")).strip()
    if r.returncode: out = ""; print("CLI error:", r.stderr[-300:])
    e = errors(words(line), words(out)); n = len(words(line))
    bad[group] += e; total[group] += n
    print(f"{v:9}{rate} {e:2}/{n:2}  {out}", flush=True)
rates = ", ".join(f"{g} {100 * bad[g] / total[g]:.1f}%" for g in LINES)
print(f"RESULT {model} words={'yes' if prompt else 'no'}: wrong words: {rates}, {len(clips)} clips, {time.time() - start:.0f}s")
