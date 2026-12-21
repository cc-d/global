curl -s https://beacon.nist.gov/beacon/2.0/pulse/last \
  | jq -r '.pulse.outputValue' \
  | xxd -r -p
