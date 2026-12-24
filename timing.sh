# shellcheck shell=bash
# Only log event names and timestamps, never command arguments.
case "$0" in
  */src/scripts/run.sh|/tmp/install.sh) ;;
  *) return 0 ;;
esac

mark_phase() {
  printf 'PHASE %s %s\n' "$EPOCHREALTIME" "$1" >> /tmp/setup-timing.log
}

trace_phase() {
  # shellcheck disable=SC2016
  case $BASH_COMMAND in
    self_hosted_helper*) mark_phase prerequisites ;;
    filter_packages*) mark_phase filter ;;
    install_packages*) mark_phase install_packages ;;
    '$apt_install '*) mark_phase apt_install ;;
    update_lists*) mark_phase update_lists ;;
    fix_broken_packages*) mark_phase fix_broken ;;
    'add_env RUNNER_TOOL_CACHE '*) mark_phase prerequisites_done ;;
    setup_php) mark_phase php ;;
    update_php*) mark_phase update_php ;;
    switch_version*) mark_phase switch ;;
    add_packaged_php*) mark_phase packaged ;;
    'add_ppa ondrej/php'*) mark_phase repository ;;
    add_pecl*) mark_phase pecl ;;
    setup_php_builder*) mark_phase builder ;;
    'get -q -e /tmp/install.sh'*) mark_phase installer_get ;;
    'sudo curl '*) mark_phase curl ;;
    'bash /tmp/install.sh'*)
      if [[ -f /tmp/candidate.sh && $repo = php-builder ]]; then cp /tmp/candidate.sh /tmp/install.sh; fi
      mark_phase installer_start ;;
    record_php_manifest*) mark_phase record_manifest ;;
    check_php_manifest*) mark_phase check_manifest ;;
    extract_build*) mark_phase extract ;;
    'updated_version='*) mark_phase update_done ;;
    configure_php) mark_phase configure ;;
    'step_log '*Extensions*) mark_phase extensions; trap - DEBUG ;;
  esac
}

set -T
trap trace_phase DEBUG
