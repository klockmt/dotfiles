# shellcheck shell=bash
# A local model for OpenCode: llama.cpp behind a user socket, which starts it on the first request and ends it
# after 10 idle minutes. post-install.sh sources this file; run, sudo_run, put_file, say and warn come from there.

LLM_FILE=LFM2.5-8B-A1B-SOMPOA-heresy.i1-Q4_K_M.gguf   # llm-local.service loads this name
LLM_REPO=https://huggingface.co/mradermacher/LFM2.5-8B-A1B-SOMPOA-heresy-i1-GGUF
LLM_URL=$LLM_REPO/resolve/e19117912a7b1d76e6380a07b5e30260d72e8f2d/$LLM_FILE
LLM_SHA256=9de131a21491408815a6bc604c2ed8ad692b46e4b9e2094fc06aa9585f5fa7e1

# setup_local_llm: only where it was measured, a Ryzen 7 7735HS with 16 GB, whose GPU runs the model from RAM.
setup_local_llm() {
    is_7735hs || return 0
    say "Local model for OpenCode: $LLM_FILE"
    sudo_run pacman -S --needed llama-cpp ggml-vulkan || { warn "llama.cpp did not install; no local model"; return 0; }
    raise_gpu_memory
    fetch_model || return 0
    add_local_provider
    run systemctl --user enable --now llm-local.socket || warn "llm-local.socket did not start: systemctl --user status llm-local.socket"
}

# raise_gpu_memory: the initramfs loads the GPU driver, so it needs the setting too.
raise_gpu_memory() {
    local conf=/etc/modprobe.d/ttm.conf
    if root_check cmp -s "$HERE/files$conf" "$conf"; then return 0; fi
    put_file "$HERE/files$conf" "$conf" 644
    sudo_run limine-mkinitcpio || warn "the initramfs was not rebuilt: the GPU keeps its old memory limit"
}

# fetch_model: 4.8 GB, moved into place only when complete and with the expected content.
fetch_model() {
    local file=$HOME/models/$LLM_FILE
    if [[ -e $file ]]; then return 0; fi
    run mkdir -p "$HOME/models"
    if run curl -fL --retry 3 -o "$file.part" "$LLM_URL" && (verify_sha256 "$file.part" "$LLM_SHA256"); then
        run mv "$file.part" "$file"
        return 0
    fi
    rm -f "$file.part"
    warn "the local model was not downloaded; run this script again"
    return 1
}

# add_local_provider: name the model in OpenCode's settings, which klock-harness has written by now.
add_local_provider() {
    local conf=$HOME/.config/opencode/opencode.json merged
    if jq -e '.providers.local' "$conf" >/dev/null 2>&1; then return 0; fi
    if [[ $DRY_RUN == 1 ]]; then echo "+ add the local model to $conf"; return 0; fi
    if merged=$(jq -s '.[0] * .[1]' "$conf" "$HERE/files/opencode/local-model.json"); then
        printf '%s\n' "$merged" > "$conf"
    else
        warn "the local model was not added to $conf: see the output above"
    fi
}
