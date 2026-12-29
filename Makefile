# Alien Repository Template Makefile
# Pin your upstream Alien checkout via ALIEN_DIR (matching ALIEN_REV), or put `alien` on PATH.

ifeq ($(strip $(ALIEN_DIR)),)
override ALIEN_DIR := $(shell if [ -x "../alien/build/alien" ]; then printf '%s' "../alien"; elif a=$$(command -v alien 2>/dev/null); then rp=$$(readlink -f "$$a" 2>/dev/null || realpath "$$a" 2>/dev/null || printf '%s' "$$a"); dirname "$$(dirname "$$rp")"; else printf '%s' "../alien"; fi)
endif

ALIEN_DIR_SQ := $(subst ','\'',$(ALIEN_DIR))
ALIEN_BIN_DIR := $(shell ALIEN_DIR='$(ALIEN_DIR_SQ)' sh -c 'if [ -x "$$ALIEN_DIR/build/alien" ]; then printf "%s" "$$ALIEN_DIR/build"; elif [ -x "$$ALIEN_DIR/bin/alien" ]; then printf "%s" "$$ALIEN_DIR/bin"; else printf "%s" "$$ALIEN_DIR/build"; fi')
ALIEN_LIB_DIR := $(shell ALIEN_DIR='$(ALIEN_DIR_SQ)' sh -c 'chk() { [ -d "$$1" ] && [ -f "$$1/str.aln" ] && [ -f "$$1/sh.aln" ]; }; canon() { readlink -f "$$1" 2>/dev/null || realpath "$$1" 2>/dev/null || printf "%s" "$$1"; }; b=""; if [ -x "$$ALIEN_DIR/build/alien" ]; then b="$$ALIEN_DIR/build/alien"; elif [ -x "$$ALIEN_DIR/bin/alien" ]; then b="$$ALIEN_DIR/bin/alien"; fi; rp=""; if [ -n "$$b" ]; then rp=$$(canon "$$b"); fi; rpar=""; if [ -n "$$rp" ]; then rpar=$$(dirname "$$(dirname "$$rp")"); fi; if [ -x "$$ALIEN_DIR/build/alien" ]; then for d in "$$ALIEN_DIR/lib" "$$rpar/lib" "$$ALIEN_DIR/share/alien/lib" "$$ALIEN_DIR/lib/alien" "$$rpar/share/alien/lib" "$$rpar/lib/alien"; do if chk "$$d"; then canon "$$d"; exit 0; fi; done; else for d in "$$ALIEN_DIR/share/alien/lib" "$$ALIEN_DIR/lib/alien" "$$rpar/share/alien/lib" "$$rpar/lib/alien" "$$rpar/lib" "$$ALIEN_DIR/lib"; do if chk "$$d"; then canon "$$d"; exit 0; fi; done; fi; printf "%s" "$$ALIEN_DIR/lib"')
ALIEN_BIN := $(ALIEN_BIN_DIR)/alien
ALIEN_RUN := $(ALIEN_BIN_DIR)/alien-run
ALIEN_FMT := $(ALIEN_BIN_DIR)/alien-fmt
ALIEN_BIN_SQ := $(subst ','\'',$(ALIEN_BIN))
ALIEN_LIB_SQ := $(subst ','\'',$(ALIEN_LIB_DIR))
PREFIX ?= $(if $(strip $(HOME)),$(HOME)/.local,)
DESTDIR ?=
PREFIX_SQ := $(subst ','\'',$(PREFIX))
DESTDIR_SQ := $(subst ','\'',$(DESTDIR))
CHECK_HEAD ?= HEAD

.PHONY: build install uninstall clean install-hooks check test test-mcp test-pit eval-axes

# Compile the standalone native `build/alien-migrate` binary.
build:
	@set -eu; \
	ABIN='$(ALIEN_BIN_SQ)'; ALIB='$(ALIEN_LIB_SQ)'; \
	if [ ! -x "$$ABIN" ] || [ ! -f "$$ALIB/str.aln" ] || [ ! -f "$$ALIB/sh.aln" ]; then \
	  printf 'build: missing %s or Alien stdlib at %s (set ALIEN_DIR or add alien to PATH)\n' "$$ABIN" "$$ALIB" >&2; \
	  exit 1; \
	fi; \
	mkdir -p build; \
	"$$ABIN" --lib-dir "$$ALIB" --lib-dir src --file src/cli.aln --bin build/alien-migrate

# Install the native `alien-migrate` binary into $(DESTDIR)$(PREFIX)/bin.
install: build
	@set -eu; \
	PFX='$(PREFIX_SQ)'; DST='$(DESTDIR_SQ)'; \
	if [ -z "$$(printf '%s' "$$PFX" | tr -d '[:space:]')" ]; then \
	  echo "install: PREFIX is empty (set PREFIX or HOME)" >&2; \
	  exit 1; \
	fi; \
	BINDIR="$$DST$$PFX/bin"; \
	install -d "$$BINDIR"; \
	install -m 0755 build/alien-migrate "$$BINDIR/alien-migrate"; \
	printf '[OK] Installed alien-migrate to %s/alien-migrate\n' "$$BINDIR"; \
	case ":$$PATH:" in \
	  *:"$$PFX/bin":*) ;; \
	  *) printf '[NOTE] Add %s/bin to PATH (e.g. export PATH="%s/bin:$$PATH")\n' "$$PFX" "$$PFX" ;; \
	esac

# Remove the installed `alien-migrate` binary from $(DESTDIR)$(PREFIX)/bin.
uninstall:
	@set -eu; \
	PFX='$(PREFIX_SQ)'; DST='$(DESTDIR_SQ)'; \
	if [ -z "$$(printf '%s' "$$PFX" | tr -d '[:space:]')" ]; then \
	  echo "uninstall: PREFIX is empty (set PREFIX or HOME)" >&2; \
	  exit 1; \
	fi; \
	rm -f "$$DST$$PFX/bin/alien-migrate"

# Remove local build artifacts.
clean:
	@rm -rf build

# Atomically install immutable trusted hooks, all 5 Alien toolchain binaries, Alien lib/,
# and tools/scripts/ into <git-common-dir>/alien-trusted-hooks.d/v-<sha256-16>, verify
# check_pre_push.aln --self-test from the snapshot, and point core.hooksPath at it.
install-hooks:
	@set -eu; \
	if command -v sha256sum >/dev/null 2>&1; then \
	  SHA_CMD="sha256sum"; \
	  SHA_CHK="sha256sum -c --status"; \
	elif command -v shasum >/dev/null 2>&1; then \
	  SHA_CMD="shasum -a 256"; \
	  SHA_CHK="shasum -a 256 -c -s"; \
	else \
	  echo "install-hooks: neither sha256sum nor shasum found (fail-closed)" >&2; \
	  exit 1; \
	fi; \
	for bin in alien alien-compiler alien-fmt alien-run alien-test; do \
	  if [ ! -x "$(ALIEN_BIN_DIR)/$$bin" ]; then \
	    echo "install-hooks: missing $(ALIEN_BIN_DIR)/$$bin (set ALIEN_DIR or build Alien toolchain)" >&2; \
	    exit 1; \
	  fi; \
	done; \
	if [ ! -d "$(ALIEN_LIB_DIR)" ]; then \
	  echo "install-hooks: missing $(ALIEN_LIB_DIR) (set ALIEN_DIR to your alien checkout)" >&2; \
	  exit 1; \
	fi; \
	CDIR=$$(cd "$$(git -c core.hooksPath=/dev/null rev-parse --git-common-dir)" && pwd -P); \
	VROOT="$$CDIR/alien-trusted-hooks.d"; \
	mkdir -p "$$VROOT"; \
	STAGE=$$(mktemp -d "$$VROOT/stage-XXXXXXXX"); \
	INV_TMP=$$(mktemp -d "$${TMPDIR:-/tmp}/install-hooks-inv-XXXXXX"); \
	cleanup() { \
	  if [ -n "$$STAGE" ] && [ -d "$$STAGE" ]; then \
	    chmod -R u+w "$$STAGE" 2>/dev/null || true; \
	    rm -rf "$$STAGE"; \
	    STAGE=""; \
	  fi; \
	  if [ -n "$$INV_TMP" ] && [ -d "$$INV_TMP" ]; then rm -rf "$$INV_TMP"; INV_TMP=""; fi; \
	}; \
	on_sig() { cleanup; exit 130; }; \
	trap 'cleanup' EXIT; \
	trap 'on_sig' HUP INT TERM; \
	mkdir -p "$$STAGE/tools"; \
	cp -f .githooks/pre-commit "$$STAGE/pre-commit"; \
	cp -f .githooks/pre-push "$$STAGE/pre-push"; \
	for bin in alien alien-compiler alien-fmt alien-run alien-test; do \
	  cp -f "$(ALIEN_BIN_DIR)/$$bin" "$$STAGE/$$bin"; \
	done; \
	cp -R "$(ALIEN_LIB_DIR)" "$$STAGE/lib"; \
	cp -R tools/scripts "$$STAGE/tools/scripts"; \
	find "$$STAGE" ! -type f ! -type d > "$$INV_TMP/stage.bad"; \
	if [ -s "$$INV_TMP/stage.bad" ]; then \
	  echo "install-hooks: symlinks or special files forbidden inside snapshot (fail-closed)" >&2; \
	  exit 1; \
	fi; \
	chmod 0755 "$$STAGE/pre-commit" "$$STAGE/pre-push" "$$STAGE/alien" "$$STAGE/alien-compiler" \
	  "$$STAGE/alien-fmt" "$$STAGE/alien-run" "$$STAGE/alien-test" "$$STAGE/tools/scripts/check_pre_push.aln"; \
	PATH="/usr/bin:/bin" "$$STAGE/alien-run" --lib-dir "$$STAGE/lib" \
	  "$$STAGE/tools/scripts/check_pre_push.aln" --self-test >/dev/null; \
	(cd "$$STAGE" && LC_ALL=C find . ! -name . -print0 > "$$INV_TMP/stage.all.nul"); \
	tr '\n' '\001' < "$$INV_TMP/stage.all.nul" | tr '\0' '\n' > "$$INV_TMP/stage.all.raw"; \
	if grep -q "$$(printf '\001')" "$$INV_TMP/stage.all.raw" 2>/dev/null; then \
	  echo "install-hooks: newline forbidden in snapshot path (fail-closed)" >&2; \
	  exit 1; \
	fi; \
	(cd "$$STAGE" && LC_ALL=C find lib tools/scripts -type f -print0 > "$$INV_TMP/sub.nul"); \
	{ printf '%s\n' pre-commit pre-push alien alien-compiler alien-fmt alien-run alien-test; \
	  tr '\0' '\n' < "$$INV_TMP/sub.nul"; } | LC_ALL=C sort > "$$INV_TMP/all.sorted"; \
	(cd "$$STAGE" && tr '\n' '\0' < "$$INV_TMP/all.sorted" | xargs -0 $$SHA_CMD > .hook-manifest.sha256); \
	HASH16=$$($$SHA_CMD "$$STAGE/.hook-manifest.sha256" | awk '{print substr($$1, 1, 16)}'); \
	find "$$STAGE/lib" "$$STAGE/tools/scripts" -type f -exec chmod 0444 {} +; \
	chmod 0555 "$$STAGE/pre-commit" "$$STAGE/pre-push" "$$STAGE/alien" "$$STAGE/alien-compiler" \
	  "$$STAGE/alien-fmt" "$$STAGE/alien-run" "$$STAGE/alien-test" "$$STAGE/tools/scripts/check_pre_push.aln"; \
	chmod 0444 "$$STAGE/.hook-manifest.sha256"; \
	chmod -R a-w "$$STAGE"; \
	VDIR="$$VROOT/v-$$HASH16"; \
	SBASE=$$(basename "$$STAGE"); \
	verify_vdir() { \
	  d="$$1"; \
	  [ -s "$$d/.hook-manifest.sha256" ] || return 1; \
	  find "$$d" ! -type f ! -type d > "$$INV_TMP/chk.bad" || return 1; \
	  [ ! -s "$$INV_TMP/chk.bad" ] || return 1; \
	  cmp -s "$$STAGE/.hook-manifest.sha256" "$$d/.hook-manifest.sha256" || return 1; \
	  (cd "$$d" && LC_ALL=C find . ! -name . -print0 > "$$INV_TMP/chk.all.nul") || return 1; \
	  tr '\n' '\001' < "$$INV_TMP/chk.all.nul" | tr '\0' '\n' > "$$INV_TMP/chk.all.raw"; \
	  if grep -q "$$(printf '\001')" "$$INV_TMP/chk.all.raw" 2>/dev/null; then return 1; fi; \
	  (cd "$$d" && LC_ALL=C find . -type f ! -path './.hook-manifest.sha256' -print0 > "$$INV_TMP/chk.nul") || return 1; \
	  tr '\0' '\n' < "$$INV_TMP/chk.nul" | sed 's|^\./||' | LC_ALL=C sort > "$$INV_TMP/chk.actual"; \
	  awk '{sub(/^[^[:space:]]+[[:space:]]+\*?/, ""); print}' "$$d/.hook-manifest.sha256" | LC_ALL=C sort > "$$INV_TMP/chk.expect"; \
	  cmp -s "$$INV_TMP/chk.actual" "$$INV_TMP/chk.expect" || return 1; \
	  (cd "$$d" && $$SHA_CHK .hook-manifest.sha256); \
	}; \
	if ! verify_vdir "$$STAGE"; then \
	  echo "install-hooks: freshly staged snapshot failed pre-publish inventory/manifest check (fail-closed)" >&2; \
	  exit 1; \
	fi; \
	if [ -d "$$VDIR" ]; then \
	  if verify_vdir "$$VDIR"; then \
	    cleanup; \
	  else \
	    echo "install-hooks: existing snapshot $$VDIR failed integrity check (fail-closed); recover with: chmod -R u+w '$$VDIR' && rm -rf '$$VDIR' && make ALIEN_DIR=<path-to-alien> install-hooks" >&2; \
	    exit 1; \
	  fi; \
	else \
	  if mv -T "$$STAGE" "$$VDIR" 2>/dev/null; then \
	    STAGE=""; \
	  elif [ ! -d "$$VDIR" ] && mv "$$STAGE" "$$VDIR" 2>/dev/null && [ ! -e "$$VDIR/$$SBASE" ]; then \
	    STAGE=""; \
	  elif [ -d "$$VDIR" ] && verify_vdir "$$VDIR"; then \
	    cleanup; \
	  else \
	    echo "install-hooks: failed to atomically publish snapshot $$VDIR" >&2; \
	    exit 1; \
	  fi; \
	fi; \
	set_cfg() { \
	  scope="$$1"; \
	  n=0; \
	  until git config "$$scope" core.hooksPath "$$VDIR" 2>/dev/null; do \
	    n=$$((n + 1)); \
	    if [ "$$n" -ge 40 ]; then git config "$$scope" core.hooksPath "$$VDIR"; fi; \
	    sleep 0.05; \
	  done; \
	}; \
	set_cfg --local; \
	SCOPE=""; \
	if [ "$$(git config --bool --get extensions.worktreeConfig 2>/dev/null || echo false)" = "true" ]; then \
	  set_cfg --worktree; \
	  SCOPE=" (worktree + local config)"; \
	fi; \
	EFF=$$(git config --includes --get core.hooksPath 2>/dev/null || true); \
	if [ "$$EFF" != "$$VDIR" ]; then \
	  echo "install-hooks: effective core.hooksPath ('$$EFF') != '$$VDIR'; inspect 'git config --show-origin --includes --get-all core.hooksPath'" >&2; \
	  exit 1; \
	fi; \
	echo "[OK] Installed and verified trusted hooks + 5-binary toolchain in $$VDIR$$SCOPE"

# Run the Pure-Alien gate self-test, staged/HEAD gate check, and alien-fmt --check on tracked .aln/.als files.
check:
	@set -eu; \
	if [ ! -x "$(ALIEN_RUN)" ] || [ ! -x "$(ALIEN_FMT)" ]; then \
	  echo "check: missing $(ALIEN_RUN) or $(ALIEN_FMT) (set ALIEN_DIR to your alien checkout)" >&2; \
	  exit 1; \
	fi; \
	ALIEN_TRUSTED_FMT="$(ALIEN_FMT)" "$(ALIEN_RUN)" --lib-dir "$(ALIEN_LIB_DIR)" tools/scripts/check_pre_push.aln --self-test; \
	ZERO_SHA=0000000000000000000000000000000000000000; \
	TREF=$$(git -c core.hooksPath=/dev/null show-ref --verify --hash refs/remotes/origin/main 2>/dev/null || true); \
	if [ -n "$(CHECK_BASE)" ]; then \
	  HEAD_SHA=$$(git -c core.hooksPath=/dev/null rev-parse --verify --end-of-options "$(CHECK_HEAD)^{commit}") || { \
	    echo "check: cannot resolve CHECK_HEAD='$(CHECK_HEAD)' to a commit (fail-closed)" >&2; \
	    exit 1; \
	  }; \
	  if [ "$(CHECK_BASE)" = "$$ZERO_SHA" ]; then \
	    ALIEN_TRUSTED_FMT="$(ALIEN_FMT)" "$(ALIEN_RUN)" --lib-dir "$(ALIEN_LIB_DIR)" tools/scripts/check_pre_push.aln --staged --bootstrap; \
	    ALIEN_TRUSTED_FMT="$(ALIEN_FMT)" "$(ALIEN_RUN)" --lib-dir "$(ALIEN_LIB_DIR)" tools/scripts/check_pre_push.aln \
	      --base "$$ZERO_SHA" --head "$$HEAD_SHA" --bootstrap --skip-review-trailer; \
	  else \
	    BASE_SHA=$$(git -c core.hooksPath=/dev/null rev-parse --verify --end-of-options "$(CHECK_BASE)^{commit}") || { \
	      echo "check: cannot resolve CHECK_BASE='$(CHECK_BASE)' to a commit (fail-closed)" >&2; \
	      exit 1; \
	    }; \
	    ALIEN_TRUSTED_FMT="$(ALIEN_FMT)" "$(ALIEN_RUN)" --lib-dir "$(ALIEN_LIB_DIR)" tools/scripts/check_pre_push.aln --staged --trusted-ref "$$BASE_SHA"; \
	    ALIEN_TRUSTED_FMT="$(ALIEN_FMT)" "$(ALIEN_RUN)" --lib-dir "$(ALIEN_LIB_DIR)" tools/scripts/check_pre_push.aln \
	      --base "$$BASE_SHA" --head "$$HEAD_SHA" --trusted-ref "$$BASE_SHA" --skip-review-trailer; \
	  fi; \
	elif [ -n "$$TREF" ]; then \
	  ALIEN_TRUSTED_FMT="$(ALIEN_FMT)" "$(ALIEN_RUN)" --lib-dir "$(ALIEN_LIB_DIR)" tools/scripts/check_pre_push.aln --staged --trusted-ref "$$TREF"; \
	  HEAD_SHA=$$(git -c core.hooksPath=/dev/null rev-parse --verify --end-of-options "$(CHECK_HEAD)^{commit}") || { \
	    echo "check: cannot resolve CHECK_HEAD='$(CHECK_HEAD)' to a commit (fail-closed)" >&2; \
	    exit 1; \
	  }; \
	  MB_SHA=$$(git -c core.hooksPath=/dev/null merge-base "$$TREF" "$$HEAD_SHA" 2>/dev/null || true); \
	  if [ -n "$$MB_SHA" ] && [ "$$MB_SHA" != "$$HEAD_SHA" ]; then \
	    ALIEN_TRUSTED_FMT="$(ALIEN_FMT)" "$(ALIEN_RUN)" --lib-dir "$(ALIEN_LIB_DIR)" tools/scripts/check_pre_push.aln \
	      --base "$$MB_SHA" --head "$$HEAD_SHA" --trusted-ref "$$MB_SHA" --skip-review-trailer; \
	  elif git -c core.hooksPath=/dev/null rev-parse --verify "$$HEAD_SHA^" >/dev/null 2>&1; then \
	    PARENT_SHA=$$(git -c core.hooksPath=/dev/null rev-parse --verify "$$HEAD_SHA^"); \
	    ALIEN_TRUSTED_FMT="$(ALIEN_FMT)" "$(ALIEN_RUN)" --lib-dir "$(ALIEN_LIB_DIR)" tools/scripts/check_pre_push.aln \
	      --base "$$PARENT_SHA" --head "$$HEAD_SHA" --trusted-ref "$$PARENT_SHA" --skip-review-trailer; \
	  else \
	    ALIEN_TRUSTED_FMT="$(ALIEN_FMT)" "$(ALIEN_RUN)" --lib-dir "$(ALIEN_LIB_DIR)" tools/scripts/check_pre_push.aln \
	      --base "$$ZERO_SHA" --head "$$HEAD_SHA" --bootstrap --skip-review-trailer; \
	  fi; \
	elif git -c core.hooksPath=/dev/null rev-parse --verify HEAD >/dev/null 2>&1 || ! git -c core.hooksPath=/dev/null diff --cached --quiet; then \
	  ALIEN_TRUSTED_FMT="$(ALIEN_FMT)" "$(ALIEN_RUN)" --lib-dir "$(ALIEN_LIB_DIR)" tools/scripts/check_pre_push.aln --staged --bootstrap; \
	fi; \
	git -c core.hooksPath=/dev/null ls-files -z ':(icase)*.aln' ':(icase)*.als' | \
	  xargs -0 sh -c 'fmt="$$1"; shift; if [ "$$#" -gt 0 ]; then "$$fmt" --check -- "$$@"; fi' _ "$(ALIEN_FMT)"

# Run repository Pure-Alien unit, bridge, verification, renderer, and pilot tests.
test: check
	@set -eu; \
	ALIEN_DIR="$(ALIEN_DIR)" PYTHON3="$${PYTHON3:-python3}" CC="$${CC:-cc}" \
	  "$(ALIEN_RUN)" --lib-dir "$(ALIEN_LIB_DIR)" --lib-dir src --lib-dir examples/tomli_pilot \
	  tests/run_tests.aln

# Run live stdio JSON-RPC 2.0 MCP server tests against build/alien-migrate.
test-mcp: build
	@set -eu; \
	ALIEN_DIR="$(ALIEN_DIR)" PYTHON3="$${PYTHON3:-python3}" \
	  "$(ALIEN_RUN)" --lib-dir "$(ALIEN_LIB_DIR)" --lib-dir src \
	  tests/test_mcp.aln

# Run live alien-pit mutation gate smoke check via build/alien-migrate mutate on a temp .als copy.
test-pit: build
	@set -eu; \
	TMPD=$$(mktemp -d "$${TMPDIR:-/tmp}/am-test-pit-XXXXXX"); \
	cleanup() { rm -rf "$$TMPD"; }; \
	trap cleanup EXIT; \
	cp -R examples/math_stats "$$TMPD/math_stats"; \
	PY="$${PYTHON3:-python3}"; \
	./build/alien-migrate mutate \
	  --target "$$TMPD/math_stats/stats_s.als" \
	  --build-cmd "./build/alien-migrate build --spec $$TMPD/math_stats/migrate.sexp --out $$TMPD/out --alien-dir $(ALIEN_DIR_SQ) --python $$PY" \
	  --test-cmd "$$PY -c \"import sys; sys.path.insert(0, '$$TMPD/out'); import math_stats; assert math_stats.sum_bytes(b'\\\\x01\\\\x02\\\\x03') == 6; assert math_stats.sum_bytes(b'') == 0\"" \
	  --kinds boundary,cond_neg \
	  --fn sum_bytes \
	  --min-score 10000 \
	  --json "$$TMPD/pit.json"

# Run live 6-level x 4-axis (24-axis) evaluation scorecard.
eval-axes: build
	@set -eu; \
	ALIEN_DIR="$(ALIEN_DIR)" PYTHON3="$${PYTHON3:-python3}" \
	  "$(ALIEN_RUN)" --lib-dir "$(ALIEN_LIB_DIR)" --lib-dir src \
	  tools/axis_eval.aln
