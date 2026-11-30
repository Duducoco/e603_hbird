#!/usr/bin/env bash
set -euo pipefail

scripts=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
root=$(realpath -e -- "$scripts/../..")
vsim="$root/vsim"
metrics=line+branch+cond+tgl+fsm

usage() {
    printf 'Usage: bash %s {build BUILD_DIR|run BUILD_DIR CASE [--asm FILE.S] [--out-dir DIR] [--keep-vdb]}\n' "$0" >&2
    exit 2
}

fail() {
    printf '%s\n' "$1" >&2
    exit 1
}

require_output_dir() {
    local path
    path=$(realpath -m -- "$1")
    case "$path" in
        "$vsim/run"/*) ;;
        "$root"|"$root"/*) fail "VCS coverage output must be under vsim/run or outside the E630 checkout: $path" ;;
    esac
}

cleanup_run() {
    if [[ -n "$index_dir" ]]; then
        rm -r -- "$index_dir"
    fi
    if (( ! published )) && [[ -d "$test_data" ]]; then
        rm -r -- "$test_data"
    fi
}

case "${1:-}" in
    build) [[ $# == 2 ]] || usage ;;
    run) [[ $# -ge 3 ]] || usage ;;
    *) usage ;;
esac
[[ -n $2 && $2 != - ]] || usage
build=$(realpath -m -- "$2")
require_output_dir "$build"
simv="$build/simv"
vdb="$build/coverage.vdb"
points="$build/points.xz"

case "$1" in
    build)
        mkdir -p -- "$build"
        exec 9<"$build"
        flock 9
        if [[ -n $(find "$build" -mindepth 1 -maxdepth 1 -print -quit) ]]; then
            fail "VCS coverage build directory must be empty: $build"
        fi

        defines=+define+E603_COVERAGE_SMOKE+N600_XLEN=64+DISABLE_SV_ASSERTION+FLASH_SIM+E603_NO_VENDOR_WAVES
        sources=("$root"/design/*/*.v "$root"/tb/*.v "$root/tb/elf_ini_mem.c")
        for source_index in "${!sources[@]}"; do
            if [[ ${sources[source_index]} == "$root/design/core/e603_core_wrapper.v" ]]; then
                sources[source_index]="$scripts/core_wrapper.sv"
            fi
        done
        if ! (
            cd -- "$build" &&
            vcs -full64 -sverilog +v2k -timescale=1ns/1ps -cm "$metrics" \
                -cm_dir "$vdb" -Mdir="$build/csrc" -o "$simv" \
                "$defines" -top tb_top "+incdir+$root/design/core+$root/design/tech+$root/design/soc+$root/tb" \
                -CC "-I$vsim" "${sources[@]}"
        ) > "$build/build.log" 2>&1; then
            fail "VCS build failed. See $build/build.log"
        fi
        [[ -x "$simv" && -d "$vdb" ]] || fail "VCS did not produce simv and coverage.vdb. See $build/build.log"
        touch -- "$build/build-ready"
        ;;
    run)
        name=$3
        [[ $name =~ ^[A-Za-z0-9_]+$ ]] || usage
        shift 3
        program="$vsim/coverage_smoke.S"
        output="$build/runs/$name"
        keep_vdb=0
        while (( $# )); do
            case "$1" in
                --asm)
                    [[ $# -ge 2 && $2 == *.S && -f $2 && -r $2 ]] || usage
                    program=$2
                    shift 2
                    ;;
                --out-dir)
                    [[ $# -ge 2 && -n $2 && $2 != --* ]] || usage
                    output=$2
                    shift 2
                    ;;
                --keep-vdb)
                    keep_vdb=1
                    shift
                    ;;
                *) usage ;;
            esac
        done
        timeout=${TIMEOUT:-30000000}
        [[ $timeout =~ ^[0-9]+$ ]] || fail "TIMEOUT must be a non-negative integer"

        [[ -d "$build" ]] || fail "No VCS coverage build at $build"
        exec 9<"$build"
        flock 9
        [[ -f "$build/build-ready" && -x "$simv" && -d "$vdb" ]] || fail "No completed VCS coverage build at $build"
        require_output_dir "$vdb"
        [[ -f "$scripts/index.py" ]] || fail "Missing VCS coverage adapter at $scripts/index.py"
        [[ -f "$program" && -r "$program" ]] || fail "Program is not a readable file: $program"
        source=$(realpath -e -- "$program")

        run_parent=$(realpath -m -- "$(dirname -- "$output")")
        run_dir="$run_parent/$(basename -- "$output")"
        test_data="$vdb/snps/coverage/db/testdata/$name"
        require_output_dir "$run_dir"
        require_output_dir "$test_data"
        case "$run_dir" in
            "$vdb"/*|"$build/csrc"/*|"$build/simv.daidir"/*)
                fail "Run output would overlap VCS build artifacts: $run_dir"
                ;;
        esac
        [[ ! -e "$run_dir" && ! -L "$run_dir" ]] || fail "Run output already exists: $run_dir"
        [[ ! -e "$test_data" && ! -L "$test_data" ]] || fail "Native VDB test $name already exists in $vdb"
        mkdir -p -- "$run_parent"
        pending=$(mktemp -d -- "$run_parent/$name.pending.XXXXXXXX")
        index_dir=
        published=0
        trap cleanup_run EXIT
        elf="$pending/program.elf"
        printf '%s\n' "$name" > "$pending/run.id"
        sha256sum < "$source" > "$pending/input.sha256"
        printf 'assembly\n' > "$pending/input.kind"
        snapshot="$pending/program.S"
        cp -- "$source" "$snapshot"
        [[ $(sha256sum < "$snapshot") == $(<"$pending/input.sha256") ]] ||
            fail "Program changed during preparation: $source"
        cross=${CROSS_COMPILE:-$root/tools/nuclei-gcc-2024.06/bin/riscv64-unknown-elf-}
        source_dir=$(dirname -- "$source")
        if ! "${cross}gcc" -march="${RISCV_ARCH:-rv64imafdc_zicsr_zifencei}" \
            -mabi="${RISCV_ABI:-lp64d}" -nostdlib -static \
            -iquote "$source_dir" -Xassembler -I -Xassembler "$source_dir" \
            -Wl,--build-id=none,--strip-all,--require-defined=_start,-Ttext=0x60000200,-e,_start \
            "$snapshot" -o "$elf" > "$pending/build.log" 2>&1; then
            fail "Program build failed. See $pending/build.log"
        fi
        sha256sum < "$elf" > "$pending/elf.sha256"

        coverage_log=()
        if (( ! keep_vdb )); then
            coverage_log=(-cm_log /dev/null)
        fi
        if ! (
            cd -- "$pending" &&
            "$simv" -cm "$metrics" -cm_dir "$vdb" -cm_name "$name" \
                "${coverage_log[@]}" "+TESTCASE=$elf" "+timeout=$timeout"
        ) > "$pending/run.log" 2>&1; then
            fail "VCS simulation failed. See $pending/run.log"
        fi
        if grep -Eq '^[[:space:]~]*((NUCLEI_)?TEST_FAIL([[:space:]~]|$)|Time Out !!!|(Fatal|Error)(:|-\[))' "$pending/run.log" ||
            ! grep -Eq '^[[:space:]~]*TEST_PASS([[:space:]~]|$)|^auto finish trigger,' "$pending/run.log"; then
            fail "VCS simulation did not pass. See $pending/run.log"
        fi

        if [[ ! -s "$points" ]]; then
            index_dir=$(mktemp -d -- "$build/.index.XXXXXXXX")
            python3 "$scripts/index.py" index "$vdb" "$index_dir/points.xz" --simv "$simv" --test "$name"
            [[ -s "$index_dir/points.xz" ]] || fail "Coverage index was not written for $name"
            mv -T -- "$index_dir/points.xz" "$points"
        fi
        python3 "$scripts/index.py" capture "$points" "$vdb" "$name" "$pending/hits.bin"
        [[ -s "$pending/hits.bin" ]] || fail "Coverage bitmap was not written for $name"
        if (( ! keep_vdb )); then
            rm -r -- "$test_data"
        fi
        mv -T --no-clobber -- "$pending" "$run_dir"
        [[ ! -d "$pending" ]] || fail "Run output already exists: $run_dir. See $pending"
        published=1
        printf '%s\n' "$run_dir/hits.bin"
        ;;
    *) usage ;;
esac
