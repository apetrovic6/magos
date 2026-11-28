---
name: ast-grep
description: Structural code search and rewrite with ast-grep (syntax-tree patterns, not text). Use when a search or edit depends on code structure rather than text, such as every call of a method, every binding of an attribute, or a pattern that grep would over- or under-match, and for bulk rewrites across many files or crates. Works for Rust, Nix, TypeScript, Python, Go, YAML and most other languages. Also use it to write lint rules (`ast-grep scan`).
---

# ast-grep

ast-grep matches code by its syntax tree. A pattern is ordinary code with
metavariables, so `$X.unwrap()` finds every `.unwrap()` call whatever the
receiver, and it never matches text inside a comment or a string.

Use it instead of `grep`/`rg` when the question is structural. Use `rg` for
plain text, and the code graph (codebase-memory MCP, where configured) for
"what calls this" or "what is affected" across the whole repository.

## Getting it

`ast-grep` is in the devshells of omnissiah and the rust-app-template. Outside
a devshell:

```bash
nix run nixpkgs#ast-grep -- run -l rust -p '$X.unwrap()' src/
```

## Search

```bash
ast-grep run -l rust -p '$X.unwrap()' crates/
ast-grep run -l nix  -p 'lib.mkIf $C $B' modules/
ast-grep run -l nix  -p 'import $P' .
ast-grep run -l rust -p 'fn $NAME($$$ARGS) { $$$BODY }' src/   # $$$ = zero or more nodes
ast-grep run -l nix  -p 'import $P' --json=compact .            # machine-readable
```

- `$X` matches exactly one node; `$$$X` matches a sequence (arguments,
  statements, list items). Reusing a name requires the same text:
  `$A == $A`.
- Always pass `-l <lang>`. The pattern must itself be valid code in that
  language, so for Nix a bare attribute binding (`a.b = $V;`) is not a valid
  pattern on its own. Use a rule with `kind:` instead (below).

## Rewrite

Look at the diff first, then apply it:

```bash
ast-grep run -l nix -p 'lib.mkIf $C $B' -r 'lib.mkIf ($C) $B' modules/      # prints the diff
ast-grep run -l nix -p 'lib.mkIf $C $B' -r 'lib.mkIf ($C) $B' -U modules/   # applies it
```

Rewrites are syntax-aware but not semantic. Build or evaluate afterwards
(`cargo check`, `nix eval`/`nix flake check`) and review `git diff` before
committing.

## Rules and `scan`

Anything a pattern cannot say goes in a YAML rule: node kinds, `has`/`inside`
relations, regexes, `not`. Run a single rule file with `scan -r`:

```yaml
# Flags a Nix `...targetHost = "literal";`. Addresses belong in the inventory
# and the network chart, not in a machine file. Interpolated strings are fine.
id: no-literal-targethost
language: nix
message: targetHost must come from the inventory/cartographa, not a literal
severity: error
rule:
  kind: binding
  all:
    - has: { kind: attrpath, regex: "targetHost$" }
    - has:
        kind: string_expression
        not: { has: { kind: interpolation, stopBy: end } }
```

```bash
ast-grep scan -r no-literal-targethost.yml machines/
```

`scan` exits non-zero on `severity: error`, so a rule can be a CI check or a
gate. A repository with an `sgconfig.yml` (`ruleDirs: [...]`) runs all its
rules with a plain `ast-grep scan`.

## When a pattern does not match

Print the syntax tree that ast-grep built for your pattern, and write the rule
against the real node kinds:

```bash
ast-grep run -l nix -p 'lib.mkIf $C $B' --debug-query=ast .
```

Node kinds come from the tree-sitter grammar of each language: Nix, for
example, has `binding`, `attrpath`, `apply_expression`, `select_expression`,
`string_expression` and `interpolation`.
