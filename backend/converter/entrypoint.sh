#!/usr/bin/env bash
set -euo pipefail

: "${BUCKET_NAME:?BUCKET_NAME is required}"
: "${MODEL_ID:?MODEL_ID is required}"
: "${SOURCE_KEY:?SOURCE_KEY is required}"
: "${OUTPUT_PREFIX:?OUTPUT_PREFIX is required}"

WORKDIR=/workspace
SRC_TAR="$WORKDIR/source.tar.gz"
SRC_DIR="$WORKDIR/model"
FP16_GGUF="$WORKDIR/model.fp16.gguf"
GGUF_PATH="$WORKDIR/model.gguf"
COREML_DIR="$WORKDIR/coreml"
COREML_TAR="$WORKDIR/model.mlpackage.tar"

log() { echo "[converter] $*"; }

prepare_dirs() {
	rm -rf "$WORKDIR" && mkdir -p "$WORKDIR" "$SRC_DIR" "$COREML_DIR"
}

download_source() {
	log "Downloading source s3://${BUCKET_NAME}/${SOURCE_KEY}"
	aws s3 cp "s3://${BUCKET_NAME}/${SOURCE_KEY}" "$SRC_TAR"
	log "Extracting source"
	tar -xzf "$SRC_TAR" -C "$SRC_DIR"
}

convert_to_gguf() {
	log "Converting HF -> FP16 GGUF"
	python /opt/llama.cpp/convert-hf-to-gguf.py "$SRC_DIR" --outfile "$FP16_GGUF" --outtype f16 || {
		log "convert-hf-to-gguf failed"; exit 1;
	}

	log "Quantizing to GGUF Q6_K"
	/opt/llama.cpp/quantize "$FP16_GGUF" "$GGUF_PATH" Q6_K || {
		log "quantize failed"; exit 1;
	}
}

export_coreml() {
	log "Exporting CoreML via mlc-llm"
	# mlc-llm build command; adjust model type if non-Llama architectures are used.
	python -m mlc_llm.build \
		--model "$SRC_DIR" \
		--target ios \
		--quantization q4f16_1 \
		--max-seq-len 4096 \
		--output "$COREML_DIR" || {
			log "mlc-llm build failed"; exit 1;
		}

	# Package the produced mlpackage (mlc-llm emits an .mlpackage directory)
	local pkg_dir
	pkg_dir=$(find "$COREML_DIR" -maxdepth 1 -type d -name "*.mlpackage" | head -n 1)
	if [[ -z "$pkg_dir" ]]; then
		log "No .mlpackage found in $COREML_DIR"; exit 1;
	fi
	tar -czf "$COREML_TAR" -C "$(dirname "$pkg_dir")" "$(basename "$pkg_dir")"
}

upload_outputs() {
	log "Uploading GGUF"
	aws s3 cp "$GGUF_PATH" "s3://${BUCKET_NAME}/${OUTPUT_PREFIX}/model.gguf"
	log "Uploading CoreML package tar"
	aws s3 cp "$COREML_TAR" "s3://${BUCKET_NAME}/${OUTPUT_PREFIX}/model.mlpackage.tar"
}

main() {
	prepare_dirs
	download_source
	convert_to_gguf
	export_coreml
	upload_outputs
	log "Conversion complete"
}

main "$@"
