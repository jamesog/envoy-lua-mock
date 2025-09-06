#!/bin/bash

echo "=== Envoy Lua Mock Library Test Suite ==="
echo

export LUA_PATH="$PWD/?.lua;;$LUA_PATH"

total_tests=0
passed_tests=0

function run_test() {
    local file="$1"
    if lua $file > /dev/null 2>&1; then
        echo "✓ $file passed"
        passed_tests=$((passed_tests + 1))
    else
        echo "✗ $file failed"
        echo "Running with output for debugging:"
        lua $file
    fi
}

echo "Running mock library tests..."
total_tests=$((total_tests + 1))
run_test test_mock.lua
echo

cd examples || { echo "Error: Could not change to examples directory" >&2; exit 1; }

echo "Running example tests..."
for test_file in test_*.lua; do
    echo "Running $test_file..."
    total_tests=$((total_tests + 1))
    
    run_test $test_file
    echo
done

echo "=== Test Summary ==="
echo "Total test suites: $total_tests"
echo "Passed: $passed_tests"
echo "Failed: $((total_tests - passed_tests))"

if [ "$passed_tests" -eq "$total_tests" ]; then
    echo "🎉 All tests passed!"
    exit 0
else
    echo "❌ Some tests failed!"
    exit 1
fi
