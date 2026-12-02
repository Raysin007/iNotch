# Example Makefile that reports long targets to the notch.
#
# Copy the NOTCH line and the pattern into your own Makefile. When the notch
# command is missing, every target runs plainly.
#
# Usage:
#   make -f examples/Makefile build
#   make -f examples/Makefile test

NOTCH := $(shell command -v notch 2>/dev/null)

.PHONY: build test release

build:
ifdef NOTCH
	$(NOTCH) run --title "make build" --source make --sound -- swift build
else
	swift build
endif

test:
ifdef NOTCH
	$(NOTCH) run --title "make test" --source make --sound -- swift test
else
	swift test
endif

# A multi step target with progress updates instead of a single run.
release:
ifdef NOTCH
	@ID=$$($(NOTCH) push "Release build" --progress 0 --icon shippingbox --source make); \
	swift build -c release && $(NOTCH) update "$$ID" --progress 50 --subtitle "Built"; \
	swift test && $(NOTCH) update "$$ID" --progress 90 --subtitle "Tested"; \
	$(NOTCH) done "Release ready" --id "$$ID" --sound
else
	swift build -c release && swift test
endif
