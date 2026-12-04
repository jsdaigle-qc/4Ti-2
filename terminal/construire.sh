#!/bin/sh
# Compile Écran dépressif. Il faut les outils de ligne de commande Xcode (xcode-select --install).
cd "$(dirname "$0")" && swiftc -O EcranDepressif.swift -o ecran-depressif && echo "OK → ./ecran-depressif"
