# Third-party notices

OmarCraft is MIT licensed (see `LICENSE`). Two kinds of files in this repository come from other projects and
carry their own notices, reproduced here in full.

## Lucide icons (ISC)

`docs/README.html` draws two icons from [Lucide](https://lucide.dev) 0.468.0: the rocket in the page header
and the sun of the light/dark switch (their SVG paths, combined, with equivalent path spellings). Source:
https://github.com/lucide-icons/lucide/tree/f12b0de177fbc2a6795e99be065887e72b237123

```
ISC License

Copyright (c) for portions of Lucide are held by Cole Bemis 2013-2022 as part of Feather (MIT). All other copyright (c) for Lucide are held by Lucide Contributors 2022.

Permission to use, copy, modify, and/or distribute this software for any
purpose with or without fee is hereby granted, provided that the above
copyright notice and this permission notice appear in all copies.

THE SOFTWARE IS PROVIDED "AS IS" AND THE AUTHOR DISCLAIMS ALL WARRANTIES
WITH REGARD TO THIS SOFTWARE INCLUDING ALL IMPLIED WARRANTIES OF
MERCHANTABILITY AND FITNESS. IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR
ANY SPECIAL, DIRECT, INDIRECT, OR CONSEQUENTIAL DAMAGES OR ANY DAMAGES
WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS, WHETHER IN AN
ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION, ARISING OUT OF
OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THIS SOFTWARE.
```

## ArtCraft Launcher (MIT)

The offline test fixture `tests/fixtures/catalog-2026-11-22.toml` (a full copy) is taken from
`crates/core/catalog.toml` of [ArtCraft Launcher](https://github.com/storytold/craft-launcher), offered under the
MIT License or the Apache License 2.0; OmarCraft uses it under the MIT License. It is test data for the catalog
parser, not part of the plugin's code. Source: https://github.com/storytold/craft-launcher/blob/bbb3844954d90e64c70a89ea493d0e7270478553/crates/core/catalog.toml
(Until 0.5.8 the fixtures were copies of the launcher's earlier `crates/core/src/catalog.rs`, under the same
terms.)

`tests/fixtures/launcher-catalog-2026-12-06.toml` is the same catalog as the launcher fetches it since
2026-11-27, from https://getartcraft.com/launcher-catalog.toml (built from storytold/craft-launcher at
c6362817864df42d1fbfa105d3aaca9f728d434c, as its first lines say), without its asset rows; under the same terms.
The public key in `bin/omarcraft` (`CATALOG_PUBLIC_KEY`) is the launcher's
`crates/core/assets/launcher-catalog-public-key.pem`, which OmarCraft needs to check that catalog's signature.

```
MIT License

Copyright (c) 2026 ArtCraft Team and the ArtCraft Launcher contributors

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## Not covered here

The bar and panel glyphs are characters of the Nerd Font the Omarchy shell already uses; OmarCraft ships no
copy of any font. The app names, the ArtCraft name and the apps' colours belong to their owners.
