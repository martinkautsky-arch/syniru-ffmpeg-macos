# FFmpeg for Apple Silicon (LGPL)

The video engine of the [Syniru](https://syniru.com) Media studio on the Mac.

`scripts/build-ffmpeg-macos.sh` downloads the official sources of FFmpeg, freetype, fribidi,
harfbuzz, libass and openh264, builds them statically for Apple Silicon (macOS 12 or later) and
checks the result:

- LGPL only: no GPL or non-free parts, no network protocols;
- the programs load only macOS's own libraries;
- a smoke test with what the Media studio does (H.264 + AAC, burnt-in captions, a title, silence
  detection, a picture).

The GitHub Actions workflow runs the script on a GitHub-hosted Mac. Each release holds the
program archive, the exact source archives that were used, the script and `SHA256SUMS`.

The build script is under the MIT licence (`LICENSE`). FFmpeg and the libraries keep their own
licences, included in every archive under `licenses/`.
