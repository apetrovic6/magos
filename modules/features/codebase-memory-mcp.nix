{ inputs, ... }:
{
  # Upstream's Nix build of codebase-memory-mcp segfaults before main() on every
  # start. The binary overrides malloc/free with the vendored mimalloc
  # (MI_OVERRIDE). In a dynamically linked build the shared libraries'
  # constructors run before the executable's, so libstdc++'s iostream init
  # (ios_base_library_init -> newlocale) calls free(NULL) while mimalloc's
  # _mi_page_map is still NULL, and mi_free dereferences it. Upstream's release
  # binaries are linked statically (STATIC=1), so they never hit this.
  # free(NULL) has to be a no-op anyway, so return before the page-map lookup.
  # Any non-NULL pointer came from mi_malloc, which has initialised mimalloc.
  # Drop this once upstream guards mi_free (checked against v0.12.1).
  perSystem =
    { system, ... }:
    {
      packages.codebase-memory-mcp =
        inputs.codebase-memory-mcp.packages.${system}.default.overrideAttrs
          (old: {
            postPatch = (old.postPatch or "") + ''
              substituteInPlace vendored/mimalloc/src/free.c \
                --replace-fail \
                  'void mi_free(void* p) mi_attr_noexcept {' \
                  'void mi_free(void* p) mi_attr_noexcept {
                if mi_unlikely(p == NULL) return;'
            '';
          });
    };
}
