#!/bin/bash -u

if ! [ "$(id -u)" -eq 0 ]; then
 	echo "[info] Not running as root; using rootless Python FAT12 build for macOS."
	nasm -O0 -f bin -o source/bootload/bootload.bin source/bootload/bootload.asm || exit 1
	(cd source && nasm -O0 -f bin -o kernel.bin kernel.asm) || exit 1
	(cd programs && for i in *.asm; do b=$(basename "$i" .asm); if [ "$b" = "ytube" ]; then nasm -O0 -f bin "$i" -o YTUBE.APP; elif [ "$b" = "chrome" ]; then nasm -O0 -f bin "$i" -o CHROME.APP; else nasm -O0 -f bin "$i" -o "$b.bin"; fi; done) || exit 1
	sh ./c_src/build-c-linux.sh || true
	python3 tools/mkfloppy.py || exit 1
	echo "[done] macOS rootless build completed: disk_images/gmuos.flp"
	exit 0
fi

echo "[okay] running as superuser."

vercomp() {
    [ "$1" = "$2" ] && return 0

    local IFS=.
    local i ver1=($1) ver2=($2)
    unset IFS
    if [ "${#ver1[@]}" -ne "${#ver2[@]}" ]; then
        echo "[halt] versions being compared don't have the same form!" >&2
        echo "[halt] '$1' vs '$2'" >&2
        exit 1
    fi

    for ((i = 0; i < ${#ver1[@]}; ++i)); do
        (( ${ver1[i]} > ${ver2[i]} )) && return 1
        (( ${ver1[i]} < ${ver2[i]} )) && return 2
    done

    return 0
}

nasm_version_check () {
    vercomp $1 $2
    case $? in
        0) op='=';;
        1) op='>';;
        2) op='<';;
    esac
    if [ $op = '=' ] || [ $op = '>' ]; then
        echo "[okay] nasm version at least '$2'"
        return 0
    else
        echo "[halt] nasm version is too low" >&2
        return 1
    fi
}

# Main
declare -r NASM_VER_REGEX='[0-9]+\.[0-9]+\.[0-9]+'
declare -r MINIMUM_NASM_VERSION=2.10.09
declare -r NASM_PATH=$(which nasm)

declare current_nasm_version=

if [ -z "$NASM_PATH" ]; then
	echo "[halt] nasm was not found on the system! Make sure it is named nasm and is in the path."
	exit 1
fi

current_nasm_version=$(nasm -v)

[ $? -ne 0 ] && echo '[halt] error calling nasm' >&2 && exit 1

if [[ "$current_nasm_version" =~ $NASM_VER_REGEX ]]; then
    current_nasm_version=${BASH_REMATCH[0]}
    echo "[okay] found current nasm version of '$current_nasm_version'"
else
    echo "[halt] could not determine nasm version" >&2
    exit 1
fi

nasm_version_check "$current_nasm_version" "$MINIMUM_NASM_VERSION"

[ $? -ne 0 ] && echo "[halt] nasm not found or version is incompatible" >&2 && exit 1

"$NASM_PATH" -O0 -f bin -o source/bootload/bootload.bin source/bootload/bootload.asm || exit 1
echo "[okay] assembled bootloader"

cd source
"$NASM_PATH" -O0 -f bin -o kernel.bin kernel.asm || exit 1
echo "[okay] assembled kernel"
cd ..

cd programs
for i in *.asm; do
	b="$(basename "$i" .asm)"
	if [ "$b" = "ytube" ]; then
		"$NASM_PATH" -O0 -f bin "$i" -o YTUBE.APP || exit 1
	elif [ "$b" = "chrome" ]; then
		"$NASM_PATH" -O0 -f bin "$i" -o CHROME.APP || exit 1
	else
		"$NASM_PATH" -O0 -f bin "$i" -o "$b.bin" || exit 1
	fi
	echo "[okay] assembled program: $i"
done
echo "[okay] assembled all programs"
cd ..
sh ./c_src/build-c-linux.sh || true

cp disk_images/mikeos.flp disk_images/mikeos.dmg
echo "[okay] copied floppy image"

dd conv=notrunc if=source/bootload/bootload.bin of=disk_images/mikeos.dmg || exit 1
echo "[okay] added bootloader to image"

tmp_file=$(mktemp -d /tmp/$(basename $0).XXXXXX)
[ $? -ne 0 ] && echo "[halt] error creating a temp file" >&2 && exit 1

dev=$(echo -n $(hdid -nobrowse -nomount disk_images/mikeos.dmg))
[ $? -ne 0 ] && echo "[halt] could not create disk from image" >&2 && exit 1

mount -t msdos "$dev" "$tmp_file"
[ $? -ne 0 ] && echo "[halt] could not mount "$dev"" >&2 && exit 1

cp source/kernel.bin "$tmp_file/"
cp programs/*.bin programs/*.BIN programs/*.APP programs/*.DAT programs/*.bas programs/sample.pcx programs/vedithlp.txt programs/gen.4th programs/hello.512 "$tmp_file" 2>/dev/null || true
echo "[okay] added programs to image"

diskutil umount "$tmp_file"
hdiutil detach "$dev"
rm -rf "$tmp_file"
echo "[okay] unmounted floppy image"

rm -f disk_images/mikeos.iso
mkisofs -quiet -V 'MIKEOS' -input-charset iso8859-1 -o disk_images/mikeos.iso -b mikeos.dmg disk_images/ || exit 1
echo "[okay] converted floppy to ISO-8859-1 image"
echo "[done] build completed"
