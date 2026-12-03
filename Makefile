.PHONY: format

format:
	@git ls-files -z '*.swift' | xargs -0 swift-format format --in-place
