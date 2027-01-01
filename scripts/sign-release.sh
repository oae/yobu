#!/usr/bin/env bash
# Signs a release, after which Yobu finds it: nobody is offered one that is not signed.
#   scripts/sign-release.sh TAG [FOLDER] < KEY
# TAG: v1.2.3 is of the Stable track, `nightly` of the other. KEY: the track's private key, PKCS8 DER in base64; it is only read from the standard
# input, so that it is never on a disk, in a command or on a screen.
# With a FOLDER its files are signed, and the list and its signature are left there. Without one the files that GitHub has for this tag are
# fetched and looked at, and the list goes up to them. That needs `gh`, signed in.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

tag=${1:?which tag} folder=${2:-} repo=oae/yobu
no() { echo "sign-release.sh: $*" >&2; exit 1; }
case $tag in nightly) track=nightly ;; v[0-9]*.[0-9]*.[0-9]*) track=stable ;; *) no "$tag is no tag of a release" ;; esac
commit=$(git rev-parse --verify --quiet "$tag^{commit}") || no "there is no tag $tag here: git fetch --tags"
told() { git show "$commit:$1" | sed -n "s/.*$2: str = \"\(.*\)\"$/\1/p"; }
version=$(told pkg/base/paths.blood RELEASE)
point=$(told pkg/base/updates.blood "${track^^}_KEY")
build=$(git rev-parse --short=8 "$commit")
day=$(LC_ALL=C git show -s --format=%cd --date=format:'%-d %B %Y' "$commit")
[[ -n $version && ${#point} == 130 ]] || no "$tag has no version or no key: it is older than the updates"
[[ $track == nightly || $tag == "v$version" ]] || no "the tag is $tag, its programs say $version"

work=$folder
if [[ -z $folder ]]; then
  # The tag here and the one that GitHub built from are the same commit.
  there=$(git ls-remote "https://github.com/$repo" "refs/tags/$tag" "refs/tags/$tag^{}" | tail -n 1 | cut -f 1)
  [[ $there == "$commit" ]] || no "GitHub has another $tag"
  work=$(mktemp -d)
  trap 'rm -rf "${work:?}"' EXIT
  gh release download "$tag" --repo "$repo" --dir "$work" --pattern 'yobu-linux-*' --pattern 'Yobu*'
fi
files=("$work"/yobu-linux-x86_64.tar.gz "$work"/yobu-linux-aarch64.tar.gz "$work"/Yobu-Setup.exe "$work"/Yobu.dmg)
for file in "${files[@]}"; do [[ -f $file ]] || no "${file##*/} is missing"; done
(cd "$work" && sha256sum --check --quiet -- *.sha256) || no "a file is not the one that was built"
# What the programs say is what the list will say.
says=$(tar -xzOf "${files[0]}" yobu-linux-x86_64/build/yobu | python3 -c 'import sys; d = sys.stdin.buffer.read(); print(all(w.encode() in d for w in sys.argv[1:]))' "$version" "$build" "$point")
[[ $says == True ]] || no "the programs are not from $tag"

python3 scripts/update-list.py "$track" "$version" "$build" "$day" "$(git show -s --format=%ct "$commit")" "$point" "${files[@]}"
[[ -n $folder ]] || gh release upload "$tag" --repo "$repo" --clobber "$work/yobu-update.json.sig" "$work/yobu-update.json"
