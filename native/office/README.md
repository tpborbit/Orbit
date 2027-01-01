# Word and PowerPoint files → PDF, on the device

`public/office/` holds two WebAssembly readers and the fonts they draw with. `src/import/officeWorker.ts` runs them in a
worker; nothing is sent anywhere. They are made from parts of two open-source projects (MIT OR Apache-2.0):

| file | made from | commit | patch |
|---|---|---|---|
| samut_word (.docx .doc) | https://github.com/storytold/wordcraft | fe0abc2444c1a852357e7601a5fd8035bdce8dd1 | word.patch |
| samut_slides (.pptx .ppt) | https://github.com/storytold/deckcraft | 5cd454d0aa28015be27d60e14a7d46a175baa430 | slides.patch |

What the patches change:

- lines break between Thai, Lao, Khmer and Burmese words (`crates/sea`, a dictionary from ICU4X)
- TH Sarabun New, TH SarabunPSK, Cordia, Angsana and the like are drawn in "Samut Sarabun", with the same letter widths
- the last line of a Thai Distributed paragraph is not stretched
- Thai text in the PDF can be searched and copied (SARA AM, marks beside ป ฝ ฟ, the slides' text layer)
- `crates/samut`: the two functions Samut calls, without the editors' windows

To build again: `./build.sh <an empty folder>` (Rust with wasm32-unknown-unknown, about 30 minutes), then raise `V` in
`src/import/officeWorker.ts`. Fonts: `fonts.py`
(Sarabun and Noto Sans Thai from Fontsource; TH Sarabun New is only measured, never shipped).
