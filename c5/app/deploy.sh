#!/bin/bash
# only starts the stack if every image passes the trivy scan and has a good cosign signature
# run with sudo, ex: sudo ./deploy.sh  or  sudo WEB_IMAGE=localhost:5000/c5-vuln:1.0 ./deploy.sh
cd "$(dirname "$0")"

for image in $(docker compose config --images); do
    echo "checking $image"

    if ! trivy image --insecure --quiet --severity HIGH,CRITICAL --ignore-unfixed --exit-code 1 $image; then
        echo "BLOCKED: $image has high or critical vulnerabilities"
        logger -t c5-deploy "blocked $image, trivy found high or critical vulnerabilities"
        exit 1
    fi

    if ! cosign verify --key cosign.pub --insecure-ignore-tlog=true $image > /dev/null; then
        echo "BLOCKED: $image does not have a valid signature"
        logger -t c5-deploy "blocked $image, no valid cosign signature"
        exit 1
    fi

    logger -t c5-deploy "passed $image"
done

docker compose up -d
