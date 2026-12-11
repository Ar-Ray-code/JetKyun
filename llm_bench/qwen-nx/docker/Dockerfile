# syntax=docker/dockerfile:1
# llama.cpp (llama.commit + common/patches + models/*/patches) for Jetson Xavier NX, JetPack 5.1 / L4T R35 / CUDA 11.4, SM72.
# One image provides both llama-server (host node) and ggml-rpc-server (worker nodes).
ARG BASE_IMAGE=nvcr.io/nvidia/l4t-cuda:11.4.14-runtime

FROM ${BASE_IMAGE} AS builder
SHELL ["/bin/bash", "-o", "pipefail", "-c"]
ARG LLAMA_COMMIT=59b716523f1ba73be12a9f0f51eb4c072b7fa523
# model patch sets to apply (models/<name>/patches); they touch different files and can be combined
ARG MODELS="q36 q40"
# -j2: nvcc uses >1.5 GB per job; -j4 hard-hangs an 8 GB Xavier NX without swap
ARG JOBS=2
ENV DEBIAN_FRONTEND=noninteractive
ENV PATH=/usr/local/cuda-11.4/bin:/usr/local/bin:${PATH}

RUN grep -RIl 'cuda-internal.nvidia.com' /etc/apt/sources.list /etc/apt/sources.list.d 2>/dev/null \
        | xargs -r sed -i '\|cuda-internal.nvidia.com|d'
RUN apt-get update && \
    apt-get install -y --no-install-recommends \
        ca-certificates git build-essential python3 python3-pip \
        cuda-compiler-11-4 cuda-libraries-dev-11-4 cuda-nvml-dev-11-4 && \
    python3 -m pip install --no-cache-dir cmake==3.31.10 && \
    rm -rf /var/lib/apt/lists/*

WORKDIR /src/llama.cpp
RUN git init -q && \
    git remote add origin https://github.com/ggml-org/llama.cpp.git && \
    git fetch -q --depth 1 origin "${LLAMA_COMMIT}" && \
    git checkout -q --detach FETCH_HEAD && \
    test "$(git rev-parse HEAD)" = "${LLAMA_COMMIT}"

COPY common/patches/ /patches/common/
COPY models/ /patches/models/
RUN for p in /patches/common/*.patch; do echo "apply $p"; git apply "$p"; done && \
    for m in ${MODELS}; do for p in /patches/models/$m/patches/*.patch; do echo "apply $p"; git apply "$p"; done; done

RUN cmake -S . -B build \
        -DGGML_CUDA=ON \
        -DGGML_RPC=ON \
        -DCMAKE_CUDA_ARCHITECTURES=72 \
        -DCMAKE_BUILD_TYPE=Release \
        -DLLAMA_BUILD_SERVER=ON \
        -DLLAMA_CURL=OFF \
        -DLLAMA_OPENSSL=OFF \
        -DGGML_NATIVE=OFF && \
    cmake --build build -j"${JOBS}" --target llama-server ggml-rpc-server llama-bench

FROM ${BASE_IMAGE} AS runtime
SHELL ["/bin/bash", "-o", "pipefail", "-c"]
ENV DEBIAN_FRONTEND=noninteractive
RUN grep -RIl 'cuda-internal.nvidia.com' /etc/apt/sources.list /etc/apt/sources.list.d 2>/dev/null \
        | xargs -r sed -i '\|cuda-internal.nvidia.com|d'
RUN apt-get update && \
    apt-get install -y --no-install-recommends libgomp1 ca-certificates curl && \
    rm -rf /var/lib/apt/lists/*
COPY --from=builder /src/llama.cpp/build/bin/ /opt/llama/bin/
ENV LD_LIBRARY_PATH=/opt/llama/bin:/usr/local/cuda-11.4/lib64:/usr/local/cuda-11.4/targets/aarch64-linux/lib:${LD_LIBRARY_PATH}
WORKDIR /opt/llama/bin
ENTRYPOINT ["/usr/bin/stdbuf", "-oL", "-eL"]
