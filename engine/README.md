# Local inference engine

The Flutter Android app uses MediaPipe Tasks GenAI `0.10.27`. Inference runs in the app’s isolated `:inference` process; the UI communicates with it through a bound service. The model is prepared while chat is foregrounded and released when the app leaves the foreground.

The current model configuration sets `maxTokens=768`. The app's tokenizer guard limits prompt input to 640 tokens to leave room for template overhead and generation. These are engineering limits, not evidence that the model produces safe or useful answers.

## Local model setup

The model artifact is not included in this repository. It is approximately 547 MB and is downloaded separately for local development. The example below downloads a pinned Hugging Face revision, verifies its SHA-256 before renaming it, then copies it to the app-specific storage expected by the Flutter Android app.

Run from the repository root in PowerShell:

```powershell
$base = 'https://huggingface.co/litert-community/Qwen2.5-0.5B-Instruct/resolve/49bfd323c25c9dae2118906e1f3ffd16e0729b13'
$name = 'Qwen2.5-0.5B-Instruct_multi-prefill-seq_q8_ekv1280.task'
New-Item -ItemType Directory -Force engine/models | Out-Null
curl.exe -fL "$base/$name" -o engine/models/ark.task.part
if ($LASTEXITCODE -ne 0) { throw 'Model download failed' }
$expected = 'e608953f169aeb1bd7b9155fec2559825e08453fc209b84eda3a781ed0452fd2'
$actual = (Get-FileHash engine/models/ark.task.part -Algorithm SHA256).Hash.ToLowerInvariant()
if ($actual -ne $expected) { throw "Model checksum mismatch: $actual" }
Move-Item engine/models/ark.task.part engine/models/ark.task -Force
```

With a debug build installed and the intended device selected:

```powershell
adb shell mkdir -p /sdcard/Android/data/org.ark.ark/files
adb push engine/models/ark.task /sdcard/Android/data/org.ark.ark/files/ark.task
adb shell sha256sum /sdcard/Android/data/org.ark.ark/files/ark.task
```

The device-side SHA-256 should match the pinned value above. The app currently verifies that the file has the expected byte length before loading it; it does not verify the SHA-256 itself. The explicit hash check above is therefore part of safe local setup.

## Model provenance and limitations

[Model revision and license information](https://huggingface.co/litert-community/Qwen2.5-0.5B-Instruct/tree/49bfd323c25c9dae2118906e1f3ffd16e0729b13)

The pinned LiteRT Community conversion and its upstream Qwen2.5-0.5B-Instruct model both declare Apache License 2.0. The model weights are distributed separately. Check the upstream terms and notices before redistributing the artifact. The model has produced unreliable and hallucinated answers in prototype checks. It is not validated for first aid, survival, medical or other high-risk guidance. A successful load or smoke test is not a quality or safety evaluation.
