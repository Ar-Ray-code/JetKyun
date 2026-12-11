# Toolchain-only image for incremental llama.cpp builds (source bind-mounted at /src).
ARG BASE_IMAGE=nvcr.io/nvidia/l4t-cuda:11.4.14-runtime
FROM ${BASE_IMAGE}
SHELL ["/bin/bash", "-o", "pipefail", "-c"]
ENV DEBIAN_FRONTEND=noninteractive
ENV PATH=/usr/local/cuda-11.4/bin:/usr/local/bin:${PATH}
RUN grep -RIl 'cuda-internal.nvidia.com' /etc/apt/sources.list /etc/apt/sources.list.d 2>/dev/null \
        | xargs -r sed -i '\|cuda-internal.nvidia.com|d'
RUN apt-get update && \
    apt-get install -y --no-install-recommends \
        ca-certificates git build-essential python3 python3-pip ccache \
        cuda-compiler-11-4 cuda-libraries-dev-11-4 cuda-nvml-dev-11-4 && \
    python3 -m pip install --no-cache-dir cmake==3.31.10 && \
    rm -rf /var/lib/apt/lists/*
