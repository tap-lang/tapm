PREFIX ?= /usr/local

# 产物固定写到 build/tapm（Windows 上带 .exe）。
EXE :=
ifeq ($(OS),Windows_NT)
    EXE = .exe
endif

TARGET = ./build/tapm$(EXE)

all: $(TARGET)

# tap 编译器只接受显式源文件（包模式由 tapm 驱动），这里用文件模式编译入口。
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
