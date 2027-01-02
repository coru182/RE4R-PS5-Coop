# RE4R-PS5-Coop
#
#   make test        PC build + test suite (no console, no game files)
#   make test-core   in-game core inside the simulated game (needs the PS5 SDK)
#   make regression  both, next to what has been seen working on a console (docs/confirmed.md)
#   make payloads    PS5 payloads (needs the PS5 SDK)

CC              ?= gcc
OBJDUMP         ?= llvm-objdump-18
PS5_PAYLOAD_SDK ?= /opt/ps5-payload-sdk
PS5_CC          := $(PS5_PAYLOAD_SDK)/bin/prospero-clang
PS5_HOST        ?= ps5
PS5_PORT        ?= 9021
WAIT            ?= 80

LUA_DIR := third_party/lua
CFLAGS  ?= -O2 -g
CFLAGS  += -std=c11 -D_GNU_SOURCE -Wall -Wextra -Icore -I$(LUA_DIR) -Ipayload
LUA     := $(filter-out $(addprefix $(LUA_DIR)/,lua.c luac.c onelua.c ltests.c),$(wildcard $(LUA_DIR)/*.c))
HEADERS := $(wildcard core/*.h host/*.h payload/*.h)
OBJ     := $(patsubst %.c,build/%.o,core/tdb.c core/recore.c host/image.c host/main.c $(LUA)) build/prelude.o

.PHONY: all test test-core regression payloads send clean
all: re4host

# ---- PC -------------------------------------------------------------------
re4host: $(OBJ)
	$(CC) $(CFLAGS) -o $@ $^ -lm
build/%.o: %.c $(HEADERS)
	@mkdir -p $(dir $@)
	$(CC) $(CFLAGS) -c -o $@ $<
build/prelude.c: core/prelude.lua
	@mkdir -p build
	python3 -c "d=open('core/prelude.lua','rb').read();print('#include <stddef.h>\nconst char recore_prelude[]={'+','.join(map(str,d))+',0};\nconst size_t recore_prelude_len=%d;'%len(d))" > $@
build/prelude.o: build/prelude.c
	$(CC) $(CFLAGS) -c -o $@ $<

# The console programs, running against a simulated game.
re4dump_pc: payload/tdb_dump.c payload/plat_pc.c core/tdb.c host/image.c $(HEADERS)
	$(CC) $(CFLAGS) -Ihost -o $@ $(filter %.c,$^)
re4hook_pc: payload/hook_probe.c tests/sim_hook.c payload/hook_probe.h payload/platform.h
	$(CC) $(CFLAGS) -o $@ $(filter %.c,$^) -lpthread

re4list: host/list.c core/tdb.c $(HEADERS)
	$(CC) $(CFLAGS) -o $@ $(filter %.c,$^)
relocate_pc: tests/relocate.c payload/relocate.h
	$(CC) $(CFLAGS) -o $@ $<

run_lua: tests/run_lua.c $(LUA)
	$(CC) $(CFLAGS) -o $@ $^ -lm
test: re4host re4dump_pc re4hook_pc run_lua
	./run_lua tests/test_case.lua
	./run_lua tests/test_keep.lua
	./run_lua tests/test_leave.lua
	./run_lua tests/test_bones.lua
	./run_lua tests/test_hip.lua
	./run_lua tests/test_eyes.lua
	./run_lua tests/test_fast.lua
	./run_lua tests/test_sign.lua
	./run_lua tests/test_grab.lua
	./run_lua tests/test_shape.lua
	./run_lua tests/test_models.lua
	./run_lua tests/test_kick.lua
	./run_lua tests/test_sound.lua
	./run_lua tests/test_menu.lua
	./run_lua tests/test_pages.lua
	./run_lua tests/test_both.lua
	./run_lua tests/test_panels.lua
	./run_lua tests/test_twin.lua
	./run_lua tests/test_preview.lua
	./run_lua tests/test_spin.lua
	./run_lua tests/test_assist.lua
	./run_lua tests/test_ride.lua
	./run_lua tests/test_scope.lua
	./run_lua tests/test_lamp.lua
	./run_lua tests/test_aim.lua
	./run_lua tests/test_place.lua
	./run_lua tests/test_look.lua
	./run_lua tests/test_supply.lua
	./run_lua tests/test_endless.lua
	./run_lua tests/test_pads.lua
	./run_lua tests/test_herbs.lua
	./run_lua tests/test_melee.lua
	python3 tests/test_core.py
	python3 tests/test_hook.py

# ---- core that runs inside the game ---------------------------------------
# Always built with the PS5 SDK; the simulator loads the very same binary.
CORE_FLAGS := -c -O2 -fPIC -march=x86-64-v2 -fvisibility=hidden -fno-stack-protector -Wall \
              -Icore -I$(LUA_DIR) -Iingame -D_GNU_SOURCE -DNDEBUG
CORE_SRC   := $(filter-out $(addprefix $(LUA_DIR)/,liolib.c loadlib.c linit.c),$(LUA)) \
              core/tdb.c core/recore.c ingame/ingame.c ingame/game.c ingame/hook.c build/prelude.c
build/ingame.so: $(CORE_SRC) ingame/runtime.c $(wildcard core/*.h ingame/*.h)
	@mkdir -p build/ig
	@for f in $(CORE_SRC); do $(PS5_CC) $(CORE_FLAGS) $$f -o build/ig/$$(basename $$f .c).o || exit 1; done
	$(PS5_CC) $(CORE_FLAGS) -fno-builtin ingame/runtime.c -o build/ig/runtime.o
	ld.lld -shared -Bsymbolic -z norelro -z now -e core_frame -o $@ build/ig/*.o

LOADER_SRC := payload/loader.c payload/blob.S ingame/bridge.S
LOADER_DEP := build/ingame.so build/case.lua $(wildcard ingame/*.lua payload/*.h ingame/*.h)
# What the attache case of player 2 is made of, as a report told it: see tests/case_data.py.
build/case.lua: ingame/case.json
	@mkdir -p build
	{ printf '__case = [==['; cat $<; printf ']==]\n'; } > $@
# One loader, two scripts: the co-op, which stays until the game closes, and a self test that detaches.
BUILD := $(shell sed -n 's/^C\.VERSION, C\.BUILD = "[^"]*", \([0-9]*\).*/\1/p' ingame/coop.lua)
VERSION := $(shell sed -n 's/^C\.VERSION, C\.BUILD = "Co-op \([0-9.]*\) alpha".*/\1-alpha/p' ingame/coop.lua)
COOP := -DNAME='"re4coop"' -DVERSION='"$(VERSION)"' -DBUILD='"$(BUILD)"' -DSCRIPT='"ingame/coop.lua"'
# The co-op with a shotgun, a submachine gun and endless ammunition for player 2, to try things faster.
ARMS := -DNAME='"re4coop"' -DVERSION='"$(VERSION)"' -DBUILD='"$(BUILD)"' -DSCRIPT='"build/arsenal.lua"'
build/arsenal.lua: ingame/coop.lua
	@mkdir -p build
	{ printf '__arsenal = true '; cat $<; } > $@
SELF := -DNAME='"re4lua"' -DVERSION='"1"' -DSCRIPT='"ingame/selftest.lua"' -DDETACH=1
SIM  := -DNO_BLACK_BOX -Ihost -Iingame $(LOADER_SRC) tests/sim_lua.c host/image.c -lpthread -lm -ldl
re4lua_pc: tests/sim_lua.c tests/sim_types.h host/image.c $(LOADER_SRC) $(LOADER_DEP)
	$(CC) $(CFLAGS) $(SELF) -DWAIT_S=$(WAIT) -o $@ $(SIM)
# The same with a report that is full very soon.
re4full_pc: tests/sim_lua.c tests/sim_types.h host/image.c $(LOADER_SRC) $(LOADER_DEP)
	$(CC) $(CFLAGS) $(SELF) -DWAIT_S=$(WAIT) -DREPORT_MAX=20000 -o $@ $(SIM)
re4coop_pc: tests/sim_lua.c tests/sim_types.h host/image.c $(LOADER_SRC) $(LOADER_DEP)
	$(CC) $(CFLAGS) $(COOP) -DWAIT_S=$(WAIT) -o $@ $(SIM)
re4arms_pc: tests/sim_lua.c tests/sim_types.h host/image.c build/arsenal.lua $(LOADER_SRC) $(LOADER_DEP)
	$(CC) $(CFLAGS) $(ARMS) -DWAIT_S=$(WAIT) -o $@ $(SIM)
test-core: re4lua_pc re4full_pc re4coop_pc re4arms_pc
	python3 tests/test_lua.py
	python3 tests/test_coop.py
regression: re4host re4dump_pc re4hook_pc run_lua re4lua_pc re4full_pc re4coop_pc re4arms_pc
	python3 tests/regression.py

# ---- PS5 payloads ---------------------------------------------------------
PS5_FLAGS := -std=gnu11 -O2 -Wall -Wextra -Icore -Ipayload -Iingame
# Older SDKs build fine but do not know this firmware: fail instead of shipping that payload.
CHECK_SDK = @$(OBJDUMP) -d $@ --no-show-raw-insn | grep -q '0x14230000' || { echo "ERROR: this SDK does not support firmware 14.23, use a newer one"; exit 1; }
.DELETE_ON_ERROR:

payloads: re4coop.elf re4lua.elf re4hook.elf re4dump.elf
re4coop.elf: $(LOADER_SRC) payload/plat_ps5.c $(LOADER_DEP)
	$(PS5_CC) $(PS5_FLAGS) $(COOP) -o $@ $(LOADER_SRC) payload/plat_ps5.c
	$(CHECK_SDK)
re4coop_test.elf: build/arsenal.lua $(LOADER_SRC) payload/plat_ps5.c $(LOADER_DEP)
	$(PS5_CC) $(PS5_FLAGS) $(ARMS) -o $@ $(LOADER_SRC) payload/plat_ps5.c
	$(CHECK_SDK)
re4lua.elf: $(LOADER_SRC) payload/plat_ps5.c $(LOADER_DEP)
	$(PS5_CC) $(PS5_FLAGS) $(SELF) -DWAIT_S=900 -o $@ $(LOADER_SRC) payload/plat_ps5.c
	$(CHECK_SDK)
re4hook.elf: payload/hook_probe.c payload/plat_ps5.c $(wildcard payload/*.h)
	$(PS5_CC) $(PS5_FLAGS) -o $@ $(filter %.c,$^)
	$(CHECK_SDK)
re4dump.elf: payload/tdb_dump.c payload/plat_ps5.c core/tdb.c $(HEADERS)
	$(PS5_CC) $(PS5_FLAGS) -o $@ $(filter %.c,$^)
	$(CHECK_SDK)
send: re4coop.elf
	nc -w 3 $(PS5_HOST) $(PS5_PORT) < $<

clean:
	rm -rf build re4host re4list relocate_pc re4*_pc re4*.elf
