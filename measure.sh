# These observations are confined to this benchmark. No extra network probes.
mark() {
  printf '%s %s\n' "$1" "$(/usr/bin/perl -MTime::HiRes=time -e 'printf "%.5f",time')" >> "$RUNNER_TEMP/measure.log"
}
curl() {
  case " $* " in
    *php-darwin-bootstrap.*/php_8.1-nts-release+darwin_*.tar.zst*)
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
  case "${1:-}" in
    */php-darwin-bootstrap.*/install.sh)
      # The bootstrap has verified the archive. Pin this precise controller too.
      case "$(uname -m)" in
        arm64) sum=b85aefcafec9615738e296e00f594771a7deab2e27840cc64525d08043457844 ;;
        x86_64) sum=c905eea74900753c9ec1ddd973b7812890f624f54a51b029821bec1812ab6692 ;;
        *) exit 1 ;;
      esac
      echo "$sum  $1" | shasum -a 256 -c - || exit 1
      /usr/bin/perl "$GITHUB_WORKSPACE/readers.pl" "$1" "$RUNNER_TEMP" || exit 1
      shift
      command bash "$RUNNER_TEMP/controller-$READER.sh" "$@"
      return $?
      ;;
  esac
  if [ "${repo:-}" != php-darwin ] || [ "${1:-}" != /tmp/install.sh ]; then
    command bash "$@"
    return $?
  fi
  echo '5497422b9dbf17bfd08ca946f4792f4d02b3d32d9112ad5af7e5d72c9b0f8b94  /tmp/install.sh' | shasum -a 256 -c - || exit 1
  mark INSTALLER_START
  command bash "$@" >> "$RUNNER_TEMP/measure.log" 2>&1 || exit 1
  mark INSTALLER_OK
}

function /usr/bin/curl() {
  if [[ "$*" == *file:///dev/fd/0* ]]; then
    [[ "$*" == '-q --proto =file -fsS --range '* ]] || return 1
    printf 'LOCAL_RANGE %s\n' "$6" >> "$RUNNER_TEMP/measure.log"
  fi
  command /usr/bin/curl "$@"
}
