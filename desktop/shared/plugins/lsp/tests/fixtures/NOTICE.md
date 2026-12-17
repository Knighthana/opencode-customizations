# Test fixture sources and licenses

This directory contains third-party test data. It is used only by the LSP
plugin tests. Each source is listed with the upstream repository, commit, and
license.

## `metaModel.json`

- Source: [`microsoft/language-server-protocol`](https://github.com/microsoft/language-server-protocol)
- Path: `_specifications/lsp/3.17/metaModel/metaModel.json`
- Commit: `78d0093f452920febabb3d50b89c00ce693f8c48` (2026-11-26)
- License: Creative Commons Attribution 4.0 International (CC-BY-4.0)
- License text: <https://github.com/microsoft/language-server-protocol/blob/gh-pages/LICENSE>
- Changes: none. The file is used as the protocol source of truth for method
  names, message directions, and parameter/result type references.

## `typescript/` fixtures

- Source: [`typescript-language-server/typescript-language-server`](https://github.com/typescript-language-server/typescript-language-server)
- Paths:
  - `test-data/foo.ts`
  - `test-data/bar.ts`
  - `test-data/module1.ts`
  - `test-data/module2.ts`
  - `test-data/module3.ts`
  - `test-data/rename/export.ts`
  - `test-data/rename/import1.ts`
  - `test-data/rename/import2.ts`
  - `test-data/rename1/var.ts`
- Commit: `bd67fe306b97e4e8bbb1660c1d4d6a35a04fde61` (2026-11-12)
- License: MIT. The upstream `LICENSE` includes:

  ```text
  MIT License

  Copyright (c) 2015 - present Microsoft Corporation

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

- Changes:
  - `tsconfig.json` was replaced with a smaller, self-contained config that has
    no external `types` dependencies and includes the copied fixture files.
  - `error.ts` is a project-local fixture that adds one deliberate type error
    on top of `module1.ts`.
  - `module1.ts` is unchanged; `error.ts` imports its `doStuff()`.

## `json/bad.json`

Project-local fixture: a two-line JSON document with a trailing comma, used to
test JSON language-server diagnostics. Not copied from another repository.

## Behavioral scenarios

The fake server scenarios in `tests/fixtures/fake-lsp-server.mjs` are adapted
from the scenarios in:

- [`neovim/neovim`](https://github.com/neovim/neovim)
- Path: `test/functional/fixtures/fake-lsp-server.lua`
- Commit: `3811b84409ca643c8a0dc2a32951ce096a88179f` (2026-12-01)
- License: Neovim is distributed under the Apache License 2.0 (with some
  Vim-license components). See <https://github.com/neovim/neovim/blob/master/LICENSE>.
- Use here: the scenarios (basic initialize, full-sync didOpen/didChange,
  `workspace/configuration`, lifecycle shutdown) were reimplemented in
  JavaScript for this plugin's client tests. No Lua code is copied.

The protocol method list is also checked against the official LSP meta model
above, so the tests do not rely only on the fake server's assumptions.
