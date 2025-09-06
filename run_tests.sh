#!/bin/bash

echo "=== Envoy Lua Mock Library Test Suite ==="
echo

cd examples || { echo "Error: Could not change to examples directory" >&2; exit 1; }

total_tests=0
passed_tests=0

for test_file in test_*.lua; do
    echo "Running $test_file..."
    total_tests=$((total_tests + 1))
    
    if lua "$test_file" > /dev/null 2>&1; then
        echo "✓ $test_file passed"
        passed_tests=$((passed_tests + 1))
    else
        echo "✗ $test_file failed"
        echo "Running with output for debugging:"
        lua "$test_file"
    fi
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
