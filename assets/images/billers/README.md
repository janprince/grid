# Biller marks

Each file is a 240px square WebP tile with the logo already on its ground.
`BillerMark` clips the corners, so tiles fill the square edge to edge. Filenames
are matched by `BillerBrand` in `lib/core/theme/biller_brand.dart`.

| File | Biller | Source |
|---|---|---|
| `ecg.webp` | Electricity Company of Ghana | Supplied logo |
| `gwcl.webp` | Ghana Water | GWCL app icon on the App Store (published by Afrifanom Limited) |
| `dstv.webp` | DStv | Supplied 2012 logo (`originals/dstv-logo-2012.png`), wordmark enlarged on DStv blue |
| `gotv.webp` | GOtv | Supplied wordmark (`originals/gotv-logo.jpg`), on white |
| `startimes.webp` | StarTimes | Supplied star logo (`originals/startimes-logo.jpg`), centred on white |
| `mtn.webp` | MTN | mtn.com.gh SVG logo, on MTN yellow |
| `telecel.webp` | Telecel | telecel.com.gh site icon, on white |
| `at.webp` | AT | AT Mobile App icon on the App Store |

`originals/` keeps the supplied source files the tiles were cut from. It isn't
bundled with the app (only files directly in this folder are).

These are the billers' trademarks, used to identify who is being paid. Get each
biller's written permission before public launch.

Until a file is present, `BillerMark` shows the utility's glyph on the biller's
tint, so the app works with this directory empty.
