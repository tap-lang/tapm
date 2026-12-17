PREFIX ?= /usr/local

# 产物固定写到 build/tapm（Windows 上带 .exe）。
EXE :=
ifeq ($(OS),Windows_NT)
    EXE = .exe
endif

TARGET = ./build/tapm$(EXE)

all: $(TARGET)

# 清单已改名为 tap.toml，编译器目前仍只认 package.toml；包模式的 `tap build`
# 暂不可用，先用文件模式编译入口。等 tap 侧同步后再改回 `tap build`。
$(TARGET):
	mkdir -p build
	tap -o $(TARGET) src/main.tp

test: $(TARGET)
	$(TARGET) test

install: $(TARGET)
	install -d $(DESTDIR)$(PREFIX)/bin
	install -m 755 build/tapm$(EXE) $(DESTDIR)$(PREFIX)/bin/tapm$(EXE)

uninstall:
	rm -f $(DESTDIR)$(PREFIX)/bin/tapm$(EXE)

# 清理生成的文件
clean:
	rm -rf ./build
