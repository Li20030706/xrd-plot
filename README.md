# xrd-plot

Draw publication-ready **stacked XRD figures** — sample pattern on top, reference
cards (PDF / JCPDS) as sticks below — through either **Origin COM** or a headless
**MATLAB** backend. Both renderers share the same peak finding, card library and
fixed page geometry.

![demo](docs/demo.png)

## Features

- **Peak finding** from Rigaku or Bruker RAW text (`[Data]` section, comma or whitespace separated) and plain two-column files
- **Reference card library**: import JADE `PDF#xxxx.txt` exports or compute a comparison pattern from a COD CIF
- **Two linked layers**: sample line on layer 1, card sticks on a child/overlay layer (X linked, independent Y)
- **Automatic labels**: hkl for matched strong peaks, plus `Phase PDF#xx-xxxx` captions; uncarded patterns can show numerical peak positions only
- **Visual self-check** before final export: text boxes are checked against the rendered curve and axes
- **Deliverables**: 300 dpi TIF (2529 × 2220) plus `.opju` (Origin) or editable `.fig` and a rerun `.m` (MATLAB)
- **Safe outputs**: every target is checked before rendering; `--force` is required to overwrite

## Requirements

| What | Why |
|---|---|
| **Python 3.10+** | CLI and shared core |
| `numpy`, `scipy`, `pillow` | peak finding and image probing |
| **Windows + OriginPro 2021+, already running** | only for `--backend origin` |
| **MATLAB R2026a** | only for `--backend matlab`; runs with `-nosplash -nodesktop -batch` |
| *optional* `pywin32` | Origin COM only |
| *optional* `pymatgen` | only for `xrd_cards.py --from-cod` |
| *optional* JADE 6.5+ | to export reference cards as `PDF#xxxx.txt` |

```bash
pip install -r requirements.txt
# Origin only:
pip install -r requirements-origin.txt
```

## Tests

```bash
python -m unittest discover -s tests -t . -v
```

MATLAB integration tests are skipped when `matlab` is not on `PATH`. Set
`MATLAB_BIN` to the MATLAB executable to run the rendering, pixel and negative
control tests as well.

## Quick start

```bash
# 1. inspect peaks
python xrd_peaks.py examples/demo.txt

# 2. import a JADE card into a local, untracked database
python xrd_cards.py --cards-json xrd_cards.local.json \
  --import "/path/to/PDF#00-0000.txt" --key Cu2O
python xrd_cards.py --cards-json xrd_cards.local.json --list

# 3. headless MATLAB render with the synthetic demo card
python xrd_plot.py examples/demo.txt --backend matlab \
  --cards Demo --smooth 15 --peaks 3 --outdir figures \
  --matlab-bin "/path/to/matlab"

# 4. measured pattern without assigning a phase
python xrd_plot.py measured.txt --backend matlab --cards --outdir figures

# 5. original Origin route (Origin must be open)
python xrd_plot.py measured.txt --backend origin --cards Demo
```

The first `--import` creates the local database and any missing parent
directories automatically. Read-only commands such as `--list` report a readable
error when the selected database does not exist.

Outputs use the input stem by default. MATLAB writes `<stem>.tif`, `<stem>.fig`
and `xrd_run_<stem>.m`; the generated function embeds the complete plot spec and
can be rerun from MATLAB with `xrd_run_<stem>(true)` to overwrite, or with no
argument to keep the safe default. `--name` changes the output stem.

### Common options

| Option | Meaning |
|---|---|
| `--backend origin\|matlab` | renderer; default `origin` preserves the original route |
| `--cards NAME...` | card keys; default is empty. `--cards` explicitly requests no cards |
| `--cards-json PATH` | local card database; overrides `XRD_CARDS_JSON` |
| `--outdir DIR` | output directory; default is the script directory |
| `--peaks N` | strongest matched peaks to label (default 3); uncarded patterns show numerical positions |
| `--smooth N` | Savitzky-Golay window in points, `0` = raw |
| `--card-y V` | card-layer Y range; default 1000 → maximum sticks are 10% of the frame |
| `--x LO HI` | X range; omitted = measured range |
| `--no-labels` | no card captions or peak labels |
| `--force` | overwrite existing outputs |

The bundled `xrd_cards.json` contains only a synthetic demo phase. Real card data
stays in a local file such as `xrd_cards.local.json`, which is git-ignored. The
repository intentionally ships no third-party PDF/JCPDS peak tables.

## How it works

```text
raw txt ──xrd_peaks──► peak table (2θ, d, I/I0, FWHM)
                             │
local cards ◄─xrd_cards───────┤
                             ▼
                       xrd_core (PlotSpec)
                        ┌────┴────┐
                     Origin      MATLAB
                       │          │
                    .tif/.opju  .tif/.fig/.m
```

The fixed page is 8.43 × 7.40 in. `LAYER=(8.39, 3.49, 86.73, 79.62)` percentages
places the frame at left 0.7073 in and top 0.2583 in; `MARGIN=150` remains a style
constant and does not trigger page trimming. Layer 1 normalises the sample to
28–128 on a 0–140 axis. Layer 2 has independent Y 0–1000 and coincides with the
parent frame, so a 100% card stick is 10% of the frame height.

Origin uses a linked child layer. MATLAB uses two overlaid axes with `linkaxes`
on X only, preserving independent Y and interactive pan/zoom. Its renderer checks
text overlap by differential PNG rendering, exports a temporary image, restores
the exact fixed-page canvas, then writes the final TIF and editable FIG. A
pixel-level guard also verifies card stick colours, counts, X positions and
strongest-stick height so an obscured card layer cannot pass silently.

### Axis and legend style

- The frame is a complete 1 pt rectangle. The top and right edges have no tick
  marks; the bottom ticks point outward, matching `docs/demo.png`.
- Bottom major ticks use a fixed 10° grid and minor ticks a fixed 5° grid. At
  300 dpi the major tick measures 31 px and the minor tick 15 px, counting the
  axis row; measuring the free part only gives 30 px and 14 px. Changing `XLim`
  recomputes both grids without falling back to 5° major ticks.
- The legend is anchored to the axes frame, not the page. Its text is offset
  177/600 in from the right frame and 318/600 in from the top frame. A small
  renderer-specific compensation removes MATLAB's internal legend padding, so
  the measured text gap matches those constants. Phase captions use the same
  right offset.

### Peak label selection

- Candidate peaks must pass `max(6σ, 5% of range)` prominence and a cluster FWHM
  of at least 0.12°.
- Peaks closer than `max(0.25°, 1.5×FWHM, 30 px)` are merged into one cluster;
  only the strongest peak in each cluster becomes a candidate.
- Candidates are tried by descending height. Placement is greedy and bounded to
  ±150 px horizontally and 120 px upward. A candidate that cannot be placed is
  skipped with a printed cluster summary; rendering still succeeds.
- Peaks below 11° are treated as direct-beam/sample-holder artefacts. Without
  confirmed cards, labels contain numerical peak positions only.

## Card sources

- **JADE export (recommended)** — `PDF#xxxx.txt` contains the card's own 2θ / d / I(f) / hkl. `xrd_cards.py --import` parses it and marks the entry `source: jade`.
- **COD (Crystallography Open Database)** — free CIFs, pattern computed with pymatgen. This is a comparison pattern, not a citable PDF card.
- Anything marked `source: memory` was typed by hand and should not be trusted; the CLI prints a warning.

## Notes and limitations

- Origin must be open and idle; modal dialogs block COM calls.
- The MATLAB backend needs no Origin, display server, JVM, or `pywin32`.
- Layout constants live in `xrd_core.py`; renderer-specific code lives in `origin_backend.py`, `matlab_backend.py` and `xrd_matlab_draw.m`.
- With `--smooth 0`, a weak peak near 13.329° in the 20261023-1 measured pattern
  has FWHM about 0.0334° and is removed by the 0.12° cluster-width gate. This is
  a known labelling limitation; phase conclusions are unaffected.
- The MATLAB `XLim` listener may retain out-of-range `MinorTickValues` property
  values after zooming. The visible 5° grid is correct; the stale property values
  are not drawn.
- `docs/demo.png` is the Origin reference image and is not regenerated by the
  MATLAB backend.
- `xrd_snapshot.py` dumps an Origin graph's style for diffing manual edits.
- Scripts carry Chinese comments; this is intentional.

## License

MIT — see [LICENSE](LICENSE).
