# Runtime image from a prebuilt build dir (scripts/build.sh); context = build/bin
ARG BASE_IMAGE=nvcr.io/nvidia/l4t-cuda:11.4.14-runtime
FROM ${BASE_IMAGE}
SHELL ["/bin/bash", "-o", "pipefail", "-c"]
ENV DEBIAN_FRONTEND=noninteractive
RUN grep -RIl 'cuda-internal.nvidia.com' /etc/apt/sources.list /etc/apt/sources.list.d 2>/dev/null \
        | xargs -r sed -i '\|cuda-internal.nvidia.com|d'
RUN apt-get update && apt-get install -y --no-install-recommends libgomp1 ca-certificates curl && rm -rf /var/lib/apt/lists/*
COPY . /opt/llama/bin/
ENV LD_LIBRARY_PATH=/opt/llama/bin:/usr/local/cuda-11.4/lib64:/usr/local/cuda-11.4/targets/aarch64-linux/lib:${LD_LIBRARY_PATH}
WORKDIR /opt/llama/bin
ENTRYPOINT ["/usr/bin/stdbuf", "-oL", "-eL"]
