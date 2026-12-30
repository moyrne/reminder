SHELL := /bin/bash

# 本机私有路径（SDK/JDK/镜像）写在被 git 忽略的 Makefile.local 中，不进入仓库。
-include Makefile.local

# 用 Python realpath 兼容 Linux/macOS 符号链接解析，避免依赖特定平台的命令行参数。
resolve_executable_root = $(shell python3 -c 'import os, sys; p = os.path.realpath(sys.argv[1]); print(os.path.dirname(os.path.dirname(p)))' "$1" 2>/dev/null)

ifeq ($(strip $(FLUTTER_ROOT)),)
FLUTTER_BIN := $(shell command -v flutter 2>/dev/null)
ifneq ($(strip $(FLUTTER_BIN)),)
FLUTTER_ROOT := $(call resolve_executable_root,$(FLUTTER_BIN))
endif
endif

ifeq ($(strip $(FLUTTER_ROOT)),)
LOCAL_PROPERTIES_FLUTTER := $(shell if [ -f android/local.properties ]; then sed -n 's/^flutter\.sdk=//p' android/local.properties | tail -n 1; fi)
ifneq ($(strip $(LOCAL_PROPERTIES_FLUTTER)),)
FLUTTER_ROOT := $(LOCAL_PROPERTIES_FLUTTER)
endif
endif

ifeq ($(strip $(ANDROID_HOME)),)
ifneq ($(strip $(ANDROID_SDK_ROOT)),)
ANDROID_HOME := $(ANDROID_SDK_ROOT)
else
ANDROID_HOME := $(shell \
	if [ -f android/local.properties ]; then \
		v=$$(sed -n 's/^sdk\.dir=//p' android/local.properties | tail -n 1); \
		if [ -n "$$v" ]; then echo "$$v"; exit 0; fi; \
	fi; \
	for d in "$(HOME)/Android/Sdk" "$(HOME)/Library/Android/sdk"; do \
		if [ -d "$$d/platform-tools" ] || [ -d "$$d/cmdline-tools" ]; then echo "$$d"; break; fi; \
	done)
endif
endif

ifeq ($(strip $(JAVA_HOME)),)
ifeq ($(shell test -x /usr/libexec/java_home && echo yes),yes)
JAVA_HOME := $(shell /usr/libexec/java_home 2>/dev/null)
else
JAVA_BIN := $(shell command -v javac 2>/dev/null || command -v java 2>/dev/null)
ifneq ($(strip $(JAVA_BIN)),)
JAVA_HOME := $(call resolve_executable_root,$(JAVA_BIN))
endif
endif
endif

PUB_CACHE ?= $(HOME)/.pub-cache
ANDROID_SDK_ROOT ?= $(ANDROID_HOME)
DEVICE ?= emulator-5554
DART := "$(FLUTTER_ROOT)/bin/cache/dart-sdk/bin/dart"
FLUTTER_TOOLS := "$(FLUTTER_ROOT)/bin/cache/flutter_tools.snapshot"

export PUB_CACHE
ifneq ($(strip $(FLUTTER_ROOT)),)
export FLUTTER_ROOT
endif
ifneq ($(strip $(ANDROID_HOME)),)
export ANDROID_HOME
endif
ifneq ($(strip $(ANDROID_SDK_ROOT)),)
export ANDROID_SDK_ROOT
endif
ifneq ($(strip $(JAVA_HOME)),)
export JAVA_HOME
endif
ifneq ($(strip $(FLUTTER_STORAGE_BASE_URL)),)
export FLUTTER_STORAGE_BASE_URL
endif

export PATH := $(if $(strip $(JAVA_HOME)),$(JAVA_HOME)/bin:)$(if $(strip $(FLUTTER_ROOT)),$(FLUTTER_ROOT)/bin:)$(if $(strip $(ANDROID_HOME)),$(ANDROID_HOME)/platform-tools:$(ANDROID_HOME)/emulator:)$(PATH)

FLUTTER = $(DART) $(FLUTTER_TOOLS)
VERBOSE ?=

.PHONY: init deps codegen format analyze test test-integration build build-debug run install install-release clean prepare-cache check-flutter verify-emulator verify-release-ui

check-flutter:
	@test -n "$(FLUTTER_ROOT)" && test -x "$(FLUTTER_ROOT)/bin/cache/dart-sdk/bin/dart" || { echo "未找到 Flutter SDK：请设置 FLUTTER_ROOT、将 flutter 加入 PATH，或在未跟踪的 Makefile.local 中配置。"; exit 1; }

prepare-cache:
	@mkdir -p "$(PUB_CACHE)"

init: prepare-cache check-flutter
	@if [ ! -f pubspec.yaml ]; then $(FLUTTER) create --platforms=android --org com.moyrn --project-name reminder .; fi
	$(FLUTTER) pub get

deps: prepare-cache check-flutter
	$(FLUTTER) pub get

codegen: prepare-cache check-flutter
	$(DART) run build_runner build

format: prepare-cache check-flutter
	$(DART) format lib test

analyze: prepare-cache check-flutter
	$(FLUTTER) analyze

test: prepare-cache check-flutter
	$(FLUTTER) test $(TEST_ARGS)

INTEGRATION_TARGET ?= integration_test
test-integration: install prepare-cache check-flutter
	adb -s $(DEVICE) shell pm grant com.moyrn.reminder android.permission.POST_NOTIFICATIONS
	adb -s $(DEVICE) shell appops set com.moyrn.reminder SCHEDULE_EXACT_ALARM allow
	$(FLUTTER) test $(INTEGRATION_TARGET) -d $(DEVICE)

APP_VERSION := $(shell sed -n 's/^version:[[:space:]]*//p' pubspec.yaml | head -n 1 | cut -d+ -f1)
RELEASE_APK := dist/reminder-v$(APP_VERSION).apk

build: deps
	$(FLUTTER) build apk --release
	@mkdir -p dist
	cp build/app/outputs/flutter-apk/app-release.apk $(RELEASE_APK)
	@echo "APK 产物：$(RELEASE_APK)"

build-debug: deps
	$(FLUTTER) build apk --debug $(VERBOSE)

run: deps check-flutter
	$(FLUTTER) run -d $(DEVICE)

install: build-debug
	adb -s $(DEVICE) install -r build/app/outputs/flutter-apk/app-debug.apk

install-release: build
	adb -s $(DEVICE) install -r build/app/outputs/flutter-apk/app-release.apk

verify-emulator: install
	DEVICE=$(DEVICE) python3 tool/verify_emulator.py

verify-release-ui: build
	adb -s $(DEVICE) install -r build/app/outputs/flutter-apk/app-release.apk
	DEVICE=$(DEVICE) python3 tool/verify_release_ui.py

clean: check-flutter
	$(FLUTTER) clean
