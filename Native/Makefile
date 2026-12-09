CC ?= cc
PYTHON ?= python3
BUILD ?= build
CIVET ?= $(BUILD)/deps/civetweb
QR ?= $(BUILD)/deps/qrcodegen
TCL_CFLAGS ?= $(shell pkg-config --cflags tcl8.6 2>/dev/null || pkg-config --cflags tcl)
TCL_LIBS ?= $(shell pkg-config --libs tcl8.6 2>/dev/null || pkg-config --libs tcl)
CPPFLAGS += -I$(CIVET)/include -I$(QR)/c -I$(BUILD) $(TCL_CFLAGS) -D_FILE_OFFSET_BITS=64 -D_DEFAULT_SOURCE
CFLAGS ?= -Os
CFLAGS += -std=gnu11 -ffunction-sections -fdata-sections
LDFLAGS += -Wl,--gc-sections
ifeq ($(OS),Windows_NT)
CPPFLAGS += -D_WIN32_WINNT=0x0601 -DWIN32_LEAN_AND_MEAN
WIN_OBJECT = $(BUILD)/win_drop.o
APP_RESOURCE = $(BUILD)/qropen-res.o
WINDRES ?= windres
LIBS = -lbcrypt -liphlpapi -lws2_32 -lshell32 -lcomctl32 -Wl,-Bstatic -lwinpthread -Wl,-Bdynamic
EXT = .exe
GUI_FLAGS = -mwindows
else
LIBS = -pthread -ldl -lm
endif
CORE = $(WIN_OBJECT) $(BUILD)/server.o $(BUILD)/platform.o $(BUILD)/civetweb.o $(BUILD)/qrcodegen.o
.PHONY: all deps test
all: $(BUILD)/QrOpen$(EXT)
deps:
	$(PYTHON) dependencies.py $(BUILD)/deps
$(BUILD):
	mkdir -p $@
$(BUILD)/assets.h: embed.py brand.py desktop.tcl mobile.html mobile.js mobile.css shared.html ../images/qropen-pixel-app.png | $(BUILD)
	$(PYTHON) embed.py $@
$(BUILD)/civetweb.o: $(CIVET)/src/civetweb.c | $(BUILD)
	$(CC) $(CPPFLAGS) $(CFLAGS) -DSOCKET_TIMEOUT_QUANTUM=100 -DNO_SSL -DNO_CGI -DNO_FILES -c $< -o $@
$(BUILD)/qrcodegen.o: $(QR)/c/qrcodegen.c | $(BUILD)
	$(CC) $(CPPFLAGS) $(CFLAGS) -c $< -o $@
$(BUILD)/%.o: %.c platform.h server.h $(BUILD)/assets.h | $(BUILD)
	$(CC) $(CPPFLAGS) $(CFLAGS) -Wall -Wextra -Werror -c $< -o $@
ifeq ($(OS),Windows_NT)
$(BUILD)/qropen-res.o: installer/QrOpen.rc ../images/file-folder.ico | $(BUILD)
	$(WINDRES) -i $< -o $@
endif
$(BUILD)/QrOpen$(EXT): $(BUILD)/main.o $(CORE) $(APP_RESOURCE)
	$(CC) $(LDFLAGS) $(GUI_FLAGS) $^ $(TCL_LIBS) $(LIBS) -o $@
$(BUILD)/driver$(EXT): main.c $(CORE) $(BUILD)/assets.h
	$(CC) $(CPPFLAGS) $(CFLAGS) $(LDFLAGS) -DQROPEN_TEST main.c $(CORE) $(TCL_LIBS) $(LIBS) -o $@
test: $(BUILD)/driver$(EXT)
	$(PYTHON) tests/transfer.py $<
