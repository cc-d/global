#!/usr/bin/env zsh
set -euo pipefail

echo "=== Battery & Power Source (pmset -g batt) ==="
pmset -g batt

echo ""
echo "=== Thermal & Power Telemetry (ioreg AppleSmartBattery) ==="
ioreg -rc AppleSmartBattery | awk -F'= ' '
  /"Voltage"/            { v = $2 }
  /"Amperage"/           { a = $2 }
  /"CurrentCapacity"/    { cap = $2 }
  /"MaxCapacity"/        { max = $2 }
  /"DesignCapacity"/     { des = $2 }
  /"CycleCount"/         { cyc = $2 }
  /"Temperature"/        { temp = $2 }
  /"IsCharging"/         { chg = $2 }
  /"ExternalConnected"/  { ext = $2 }
  /"TimeRemaining"/      { rem = $2 }
  /"NominalChargeCapacity"/ { nom = $2 }
  END {
    gsub(/[^0-9-]/, "", v); gsub(/[^0-9-]/, "", a)
    gsub(/[^0-9]/, "", cap); gsub(/[^0-9]/, "", max); gsub(/[^0-9]/, "", des)
    gsub(/[^0-9]/, "", cyc); gsub(/[^0-9]/, "", temp); gsub(/[^0-9]/, "", rem)
    gsub(/[^0-9]/, "", nom)
    watts = (v * a) / 1000000.0
    temp_c = temp / 100.0
    health = (des > 0 && nom > 0) ? (nom * 100.0 / des) : 0
    printf "External Power: %s | Charging: %s\n", ext, chg
    printf "Voltage: %.3f V | Current: %d mA | Net Rate: %+.2f W\n", v/1000.0, a, watts
    printf "Charge: %s / %s mAh | Design: %s mAh | Health: %.1f%%\n", cap, max, des, health
    printf "Cycles: %s | Temp: %.1f C | Est. Remaining: %s min\n", cyc, temp_c, rem
  }
'

echo ""
echo "=== Active Power Settings (pmset -g custom) ==="
pmset -g custom | awk '
  /^(AC Power|Battery Power):/ { print; next }
  /powernap|tcpkeepalive|womp|lowpowermode|displaysleep|sleep|ttyskeepawake/ { print }'
