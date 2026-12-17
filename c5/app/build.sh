#!/bin/bash
# builds the 3 images, scans them, pushes them and signs the ones that pass
# run with sudo
set -e
cd "$(dirname "$0")"

read -s -p "cosign key password: " COSIGN_PASSWORD
echo
export COSIGN_PASSWORD

for name in web app db; do
    image=localhost:5000/c5-$name:1.0
    docker build -t $image $name
    trivy image --severity HIGH,CRITICAL --ignore-unfixed --exit-code 1 $image
    docker push $image
    digest=$(docker inspect --format '{{index .RepoDigests 0}}' $image)
    cosign sign --yes --key /home/stew222/c5-secrets/cosign.key --tlog-upload=false $digest
done
