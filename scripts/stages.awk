BEGIN { print "echo MARK controller >&2" }
/^PHP_DARWIN_PHASE=/ { split($0, a, "="); print "echo MARK " a[2] " >&2" }
/^php_darwin_(existing_paths|install_state|php_command_links|select_ruby|package_inventory) / { print "echo MARK " $1 " >&2" }
/^  read_range "\$offset" "\$bytes" \|$/ { print "  echo MARK frame \"$bytes\" \"${1:-none}\" >&2" }
/^  local statuses=\("\$\{PIPESTATUS\[@\]\}"\)/ { print; print "  echo MARK complete \"$bytes\" >&2"; next }
/^  tar --ignore-zeros -xkmpf "\$1"/ { print "  echo MARK base >&2" }
{ print }
