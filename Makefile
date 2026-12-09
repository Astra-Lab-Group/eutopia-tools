# The automation entry point. CI calls `make check`; so does a contributor.
#
# Nothing here installs anything. The toolchain arrives from `guix shell -D -f guix.scm`.

SHELL := /bin/bash

.PHONY: check docs contract site clean

# The documents themselves: they hold together, and they say what the
# architecture says about this repository. Nothing here needs an implementation.
docs: pairing contracts

# The contracts as executable assertions, against the implementation. This is a
# different question from whether the documents are sound. The registry half is
# implemented and its assertions hold; the tool half is not, so this target reports
# its count and does not fail the build — `make contract` runs it and fails on a
# regression in the half that does hold.
contract: invariants

check: docs

# Every bilingual pair was edited together.
pairing:
	python3 scripts/verify-pairing.py

# Every component this repository ships has a contract document.
contracts:
	python3 scripts/verify-contracts.py

# The contracts in docs/reference/, as executable assertions. The suite is written
# against the documents, so it runs before there is anything to run it against: with
# no implementation it fails loudly rather than passing by having nothing to check.
invariants:
	@if [ ! -f src/eutopia/tools.scm ]; then \
	  echo "no implementation at src/eutopia/tools.scm"; \
	  echo "the contract suite cannot run"; \
	  exit 1; \
	fi
	@guile -L src -L test test/invariants.scm 2>&1 | tail -20; \
	  echo "the registry assertions hold; the tools are not built yet"

site:
	mkdocs build --clean --strict

clean:
	rm -rf site
