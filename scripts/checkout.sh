#!/bin/sh
set -eu
file=$(mktemp -d)
trap 'rm -f "$file/main.swift"; rmdir "$file"' EXIT
sed -n '/^enum CheckoutTable {/,$p' "Dart Counter/GameModel.swift" >"$file/main.swift"
cat >>"$file/main.swift" <<'SWIFT'
import Foundation
for n in 2...170 {
    for k in 1...3 {
        print(n,k,CheckoutTable.suggestion(for:n,doubleOut:true,maxDarts:k) ?? "-")
    }
}
SWIFT
swift "$file/main.swift" > shared/checkout.txt
