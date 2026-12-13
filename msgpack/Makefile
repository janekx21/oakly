# Builds and tests koka-msgpack. Needs koka >= 3.1, a C compiler and msgpack-c.
#   make test      run the test suite
#   make example   run examples/person.kk
#   make gen       regenerate the arity-indexed builders in msgpack.kk
KOKA ?= koka
MSGPACK_PKG ?= $(shell pkg-config --exists msgpack-c && echo msgpack-c || echo msgpack)
KFLAGS = -i. -O2 --ccopts="$(shell pkg-config --cflags $(MSGPACK_PKG))" --cclinkopts="$(shell pkg-config --libs $(MSGPACK_PKG))"

# koka (a Haskell program) prints "invalid argument" without a UTF-8 locale
export LANG ?= C.UTF-8
export LC_ALL ?= C.UTF-8

.PHONY: test example gen clean stress
test:
	# $(KOKA) $(KFLAGS) -e test/test.kk
	$(KOKA) $(KFLAGS) -e --target js test/test.kk
	# $(KOKA) $(KFLAGS) -e test/interop.kk
example:
	echo $(KFLAGS)
	$(KOKA) $(KFLAGS) -e examples/person.kk
example-js:
	$(KOKA) $(KFLAGS) --target js -e examples/person.kk
stress:
	$(KOKA) $(KFLAGS) -e test/stress.kk
gen:
	python3 tools/gen_arity.py --patch
clean:
	rm -rf .koka
