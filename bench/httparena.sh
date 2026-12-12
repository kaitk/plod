#!/bin/sh
# Runs HttpArena's own harness (MDA2AV/HttpArena, MIT) on this machine, with
# Plod's entry (bench/httparena/plod) beside HttpArena's entries, built from
# their own Dockerfiles. goose-http's bench/httparena.sh is the model; what
# it changes in the checkout, and why, holds here too:
#
#   bench/httparena.sh validate [FRAMEWORK]   scripts/validate.sh (default plod)
#   bench/httparena.sh run                    scripts/benchmark.sh, each framework
#                                             and profile, logs into OUT
#
# - Every profile's server cpuset, 0-31,64-95 on HttpArena's 128-thread
#   machine, becomes SERVER_CPUS (0-3). So does every cpuset of the gateway
#   profiles' compose files, Plod's and the other entries' alike, through the
#   variables they read: PROXY_CPUSET, SERVER_CPUSET, EDGE_CPUSET,
#   CACHE_CPUSET, and AUTH_CPUSET, where the environment doesn't set them. A
#   proxy then shares the server's CPUs. Write a single CPU as a range, 10-10:
#   the harness reads a cpuset without "-" as a count of CPUs.
# - The load generators run in Docker (LOADGEN_DOCKER) on LOAD_CPUS (4-15) with
#   THREADS (4) threads.
# - latency-1m offers LATENCY_RATE (200,000) requests per second instead of
#   1,000,000.
# - Under Docker Desktop, the readiness probe and the cgroup CPU reads run in
#   helper containers (bench/httparena/docker-desktop.sh), and json's answer
#   checker, scripts/json_checker.py, in gcannon's container, given python3,
#   with gcannon as its child: a host-network server isn't reachable from
#   WSL.
# - On an arm64 Docker host, viltrum's image takes V's linux-arm64 release.
#
# The harness needs bash 4 and GNU tools: on macOS, run this script in a Linux
# container that drives Docker Desktop through its socket, as goose-http's
# bench/README.md describes ("HttpArena under Docker on macOS").
#
# Settings, from the environment:
#   FRAMEWORKS  plod viltrum
#   PROFILES    baseline limited-conn latency-1m latency-10k async json
#   SERVER_CPUS 0-3, LOAD_CPUS 4-15, and THREADS 4, as above
#   HTTPARENA_COMMIT  the pin below; origin/main validates what a pull request
#               to HttpArena meets (bench/httparena-submit.sh)
#   MACHINE     a short name for the machine (the host name), for OUT
#   RUNS 3 (the harness keeps the best), DURATION 5s,
#   OUT bench/results/httparena-<date>-<machine>
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
cache=${CACHE:-$HOME/.cache/plod-bench}
arena=$cache/httparena
frameworks=${FRAMEWORKS:-plod viltrum}
profiles=${PROFILES:-baseline limited-conn latency-1m latency-10k async json}
server_cpus=${SERVER_CPUS:-0-3}
machine=${MACHINE:-$(hostname -s)}
out=${OUT:-$root/bench/results/httparena-$(date -u +%Y-%m-%dT%H%M)-$machine}
case $out in /*) ;; *) out=$PWD/$out ;; esac

HTTPARENA_COMMIT=${HTTPARENA_COMMIT:-e5ffc442920685d9087cb2b9f22efcfcd7c54629}
# gcannon v0.15.0, what HttpArena's image built at that commit: json's
# --raw-dir and --seed.
GCANNON_COMMIT=ff679e1cbad7b3c59ec8454d0e97b0dfd693a6e6

if [ ! -d "$arena/.git" ]; then
    git clone -q https://github.com/MDA2AV/HttpArena.git "$arena"
fi
git -C "$arena" fetch -q origin
git -C "$arena" checkout -q -f "$HTTPARENA_COMMIT"
git -C "$arena" clean -q -fdx frameworks/plod scripts

entry=$arena/frameworks/plod
rm -rf "$entry"
cp -r "$root/bench/httparena/plod" "$entry"
sed -i "s/0-31,64-95/$server_cpus/g" "$arena/scripts/lib/profiles.sh"
export PROXY_CPUSET=${PROXY_CPUSET:-$server_cpus} SERVER_CPUSET=${SERVER_CPUSET:-$server_cpus} \
    EDGE_CPUSET=${EDGE_CPUSET:-$server_cpus} CACHE_CPUSET=${CACHE_CPUSET:-$server_cpus} \
    AUTH_CPUSET=${AUTH_CPUSET:-$server_cpus}
if docker info --format '{{.OperatingSystem}}' | grep -q 'Docker Desktop'; then
    sed -i 's|if curl -sk -o /dev/null --max-time 2 |if docker run --rm --network host curlimages/curl:8.11.1 -sk -o /dev/null --max-time 2 |' \
        "$arena/scripts/lib/framework.sh"
    cat "$root/bench/httparena/docker-desktop.sh" >>"$arena/scripts/lib/stats.sh"
    sed -i 's#^ENTRYPOINT \["gcannon"\]#RUN apt-get update -qq \&\& apt-get install -y -qq --no-install-recommends python3 \&\& rm -rf /var/lib/apt/lists/*\n&#' \
        "$arena/docker/gcannon.Dockerfile"
    sed -i -e 's#"${check\[@\]}" docker run --rm --init --network host#docker run --rm --init --network host#' \
        -e 's#"$GCANNON_IMAGE" "${args\[@\]}" 2>&1 || true#-v "$SCRIPT_DIR:$SCRIPT_DIR:ro" --entrypoint "" "$GCANNON_IMAGE" "${check[@]}" gcannon "${args[@]}" 2>\&1 || true#' \
        "$arena/scripts/lib/tools/gcannon.sh"
fi
if [ "$(docker info --format '{{.Architecture}}')" = aarch64 ]; then
    sed -i 's/v_linux\.zip/v_linux_arm64.zip/' "$arena/frameworks/viltrum/Dockerfile"
fi

export LOADGEN_DOCKER=true SKIP_TUNE=true
export GCANNON_CPUS=${LOAD_CPUS:-4-15} THREADS=${THREADS:-4}
export ZRK_RATE_LATENCY_1M=${LATENCY_RATE:-200000}
export RUNS=${RUNS:-3} DURATION=${DURATION:-5s}

docker build -q --build-arg GCANNON_REF="$GCANNON_COMMIT" -t gcannon:latest \
    -f "$arena/docker/gcannon.Dockerfile" "$arena/docker" >/dev/null

cd "$arena"
case ${1:-} in
validate)
    ./scripts/validate.sh "${2:-plod}"
    ;;
run)
    mkdir -p "$out"
    {
        echo "date: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
        echo "machine: $machine"
        echo "kernel: $(uname -r)"
        echo "cpu: $(lscpu | sed -n 's/^Model name: *//p'), $(nproc) logical CPUs"
        echo "httparena: $HTTPARENA_COMMIT, gcannon: $GCANNON_COMMIT"
        echo "plod: $(git -C "$root" rev-parse --short HEAD)$(git -C "$root" diff --quiet || echo ' (modified)')"
        echo "server cpus: $server_cpus, load cpus: $GCANNON_CPUS, threads: $THREADS"
        echo "runs: $RUNS, duration: $DURATION, latency-1m rate: $ZRK_RATE_LATENCY_1M"
        echo "docker: $(docker version --format '{{.Server.Version}}')"
    } >"$out/env.txt"
    for fw in $frameworks; do
        for p in $profiles; do
            echo "$fw $p"
            ./scripts/benchmark.sh "$fw" "$p" >"$out/$fw-$p.log" 2>&1 || echo "$fw $p: failed"
        done
    done
    echo "results: $out"
    ;;
*)
    echo "usage: bench/httparena.sh validate [FRAMEWORK] | run"
    exit 2
    ;;
esac
