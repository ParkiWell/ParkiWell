# App Store campaign

The eight App Store screenshots are one continuous picture that is cut into
panels. A sheet of blue silk runs through all of them and fills the panels of
Motion Coach. A band of glass runs behind the devices. Every screen is a capture
of the running app.

| Set | Panel | Store group |
|---|---|---|
| `iphone` | 1320 x 2868 | iPhone with Dynamic Island, large display |
| `ipad` | 2064 x 2752 | iPad 13 inch. Required because the app runs on iPad |

App Store Connect scales both sets down for smaller devices.

## How it works

```
tool/store_shots.sh          marketing/campaign/iphone.toml, ipad.toml
        │                                 │
        ▼                                 ▼
marketing/raw/<set>/*.png        campaign/scene.py (Blender)
   real app screens              silk, glass, devices, light
        │                                 │
        └────────► campaign/compose.py ◄──┘
                   screens and type
                          │
          ┌───────────────┴───────────────┐
          ▼                               ▼
marketing/appstore/<set>/       marketing/previews/<set>/
   panels for upload            pictures for review
```

The scene and the captures are separate. The renderer draws every screen black
and stores which point of a screen each pixel shows. The compositor then puts
the captures in, also where a screen is seen through the glass. A new capture
therefore needs no new render.

```
marketing/
├── generate.py             the command that makes everything for the store
├── readme.py               makes the pictures of the project README
├── campaign/
│   ├── iphone.toml         copy, layout, colors, and paths
│   ├── ipad.toml           the places and sizes that differ on iPad
│   ├── layout.py           reads a design and places the devices
│   ├── scene.py            renders the scene with Blender's Python module
│   ├── compose.py          adds the captures and the type
│   ├── checks.py           checks the finished files
│   ├── review.py           makes the review pictures
│   └── scene/              the rendered scene (not in git)
├── raw/                    captures of the app
├── appstore/               the panels to upload, in order
├── previews/               the panorama and mock store pages
└── readme/                 pictures of the project README
```

## Requirements

- macOS with Xcode and Flutter, for the captures
- Python 3.11, because the Blender module supports only that version
- About 700 MB for the Python packages

```sh
python3.11 -m venv ~/.venvs/parkiwell-marketing
source ~/.venvs/parkiwell-marketing/bin/activate
pip install -r marketing/campaign/requirements.txt
```

## Make the campaign again

Run these commands from the root of the repository, with the environment active:

```sh
tool/store_shots.sh iphone
tool/store_shots.sh ipad
python marketing/generate.py
```

The first two build the app and capture every screen, which takes about four
minutes for each device. The third writes the panels, checks them, and writes the
previews. It renders the scene when the layout, the colors, or `scene.py`
changed, and otherwise uses the last render. A render takes about four minutes on
an M4 Pro.

If the app changed and the design did not, these commands are still all you
need. Look at `previews/` afterwards, because a changed screen can move the part
that a card shows. The `crop` of a card in `iphone.toml` sets that part.

`python marketing/readme.py` makes the pictures of the project README from the
finished panels and from the captures in `raw/readme/`. It does not make
`readme/mark.webp`, the upright logo at the top.

Before you archive the app in Xcode, build it with `flutter build ios`. Xcode
otherwise still uses `tool/store_shots.dart`, the last target that Flutter built.
That app refuses to start in a release build.

## Captures

`tool/store_shots.sh` starts the app with sample records on its own simulator,
`parkiwell-store-iphone` or `parkiwell-store-ipad`. The app opens each screen by
itself and waits there for a picture. You can name scenes to capture only a part:

```sh
tool/store_shots.sh iphone home report
SKIP_BUILD=1 tool/store_shots.sh iphone session
```

- **Records:** `tool/sample_records.dart` also fills the demo app. The records
  are invented and stay on the simulator. A release build refuses them, and so
  does a capture build with a backend.
- **Clock:** every scene starts at 9:41 AM on December 30, 2026, so doses,
  greetings, and dates agree. `tool/clock_shift.c` shifts the clock of the app
  process and compiles only for the simulator.
- **Motion Coach:** the simulator has no camera, so the exercise video of the
  National Institute on Aging takes its place. The app finds the joints in the
  whole video first and then plays them back in time with the picture. The
  count and the messages are live. The report measures the same movement at 74
  percent of its size. The numbers and the text come from the app.
- **Simulators:** the script stops when another simulator is running.

## Change the design

Most changes need only `iphone.toml`. The iPad follows its copy, order, silk, and
glass, and `ipad.toml` lists what differs.

| Change | Where |
|---|---|
| Headline or supporting line | `headline` and `support` of a panel. Each entry is one line |
| Position or size of a device | `at`, `width`, and `yaw` |
| Part of a screen that a card shows | `crop`: x, y, width, and height in the capture |
| Path of the silk or the glass | `hem` and `ribbon` in `[scene]`. Glass with a greater depth than a device passes in front of it and bends its text, so keep it lower |
| Order of the panels | Move a `[[panel]]` block in `iphone.toml` |
| Number of panels | Add or remove a `[[panel]]` block in both files, because each device needs its own places |

For a quick look at the scene, render it small and without the screens:

```sh
python marketing/campaign/scene.py iphone --look --scale 0.2 --samples 24 --out /tmp/look
```

Follow [the copy guide](../docs/COPY_GUIDE.md) for every word. The pictures may
not suggest a medical result, and a movement match score needs its explanation
beside it.

## Checks

`generate.py` replaces the panels in `appstore/` only when all of these are true.
Otherwise it lists the problems, and the pictures in `previews/` show them.

- Every capture that the design names is present, and `appstore/` holds no other
  pictures.
- Each panel is an RGB PNG without transparency, in an accepted size, with an
  sRGB mark, and there are at most ten.
- Each panel is identical to its part of the panorama.
- The soft gradients show no bands.
- Every line of type keeps 60 pixels from each edge, stays out of the round corners
  that the store cuts, and has a contrast of at least 4.5 to 1.

Look at `search-light.png` and `thumbnails.png` in `previews/` as well. A
panel can pass every check and still be hard to read at the size of the store.

## Credits

The Motion Coach footage is from "Exercise, A Video from the National Institute
on Aging". Panel 2 names the source. See
`assets/motion/videos/SOURCES.md` before you use the footage elsewhere. The type
is Nunito Sans, under the SIL Open Font License.
