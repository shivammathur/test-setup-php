# These observations are confined to this benchmark. No extra network probes.
mark() {
  printf '%s %s\n' "$1" "$(/usr/bin/perl -MTime::HiRes=time -e 'printf "%.5f",time')" >> "$RUNNER_TEMP/measure.log"
}
curl() {
  case " $* " in
    *php-darwin-bootstrap.*/php_8.1-nts-release+darwin_arm64.tar.zst*)
      command curl "$@" -w '%{http_code}%{stderr}ARCHIVE %{response_code} %{size_download} %{time_starttransfer} %{time_total} %{num_redirects}\n' 2>> "$RUNNER_TEMP/measure.log"
      ;;
    *) command curl "$@" ;;
  esac
}
tar() {
  local code=0
  if [[ " $* " == *" -xkmpf "* ]]; then
    mark EXTRACT_START
    command tar "$@" || code=$?
    mark EXTRACT_END
    return "$code"
  fi
  command tar "$@"
}
bash() {
  if [ "${repo:-}" != php-darwin ] || [ "${1:-}" != /tmp/install.sh ]; then
    command bash "$@"
    return $?
  fi
  echo '5497422b9dbf17bfd08ca946f4792f4d02b3d32d9112ad5af7e5d72c9b0f8b94  /tmp/install.sh' | shasum -a 256 -c - || exit 1
  if [ "$INSTALLER" = previous ]; then
    shift
    set -- "$GITHUB_WORKSPACE/fixtures/previous-8.1.sh" "$@"
  fi
  mark INSTALLER_START
  command bash "$@" >> "$RUNNER_TEMP/measure.log" 2>&1 || exit 1
  mark INSTALLER_OK
}
