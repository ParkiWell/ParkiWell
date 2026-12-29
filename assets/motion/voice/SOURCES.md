# Coach voice recordings

The recordings in this directory are synthetic speech. They were generated
with the voice `af_heart` of
[Kokoro-82M](https://huggingface.co/hexgrad/Kokoro-82M) by hexgrad, using the
ONNX export at
[onnx-community/Kokoro-82M-v1.0-ONNX](https://huggingface.co/onnx-community/Kokoro-82M-v1.0-ONNX).
The model and its voices are published under the Apache License 2.0, which is
included in `Kokoro-LICENSE.txt`. The recordings were filtered, leveled, and
encoded for this app.

`manifest.json` maps each sentence of the coach to its file. Do not edit it by
hand. After a change to anything the coach says, run:

```sh
uv run scripts/build-coach-voice.py
```
