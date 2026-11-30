FROM ubuntu:24.04@sha256:fe81560990fae86dc4743202b2cb4d3df98d0bcf949173cecef15ce1127ef852

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        make=4.3-4.1build2 \
        yosys=0.33-5build2 \
        fpga-icestorm=0~20230218gitd20a5e9-1 \
        nextpnr-ice40=0.6-3build5 \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /work
CMD ["bash", "./verify.sh"]
