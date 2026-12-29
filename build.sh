if (
  set -o pipefail
  podman build --build-arg PNPM_VERSION=12.15.0 -t claude-sandbox ./ 2>&1 | tee ./build.log
); then
  echo "Build OK"
else
  echo "Build FAILED — see build.log"
  tail -20 ./build.log
fi
