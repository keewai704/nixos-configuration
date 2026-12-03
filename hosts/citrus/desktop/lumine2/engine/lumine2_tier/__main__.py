import os

os.environ.setdefault("PYTORCH_CUDA_ALLOC_CONF", "expandable_segments:True")

import gc
import sys

import torch
import torch.nn.functional as F
import triton
import triton.language as tl
from lumine2_tier import layers
from sash import engine

EMBED_KEY = "model.language_model.embed_tokens.weight"
VIT_STREAMED = ("qkv_fp8", "proj_fp8", "fc1_fp8", "fc2_fp8")


def _gib(size):
    return f"{size / 2**30:.2f} GiB"


def _bytes(tensor):
    return tensor.numel() * tensor.element_size()


@triton.jit
def _gather_rows(table, ids, out, width: tl.constexpr, block: tl.constexpr):
    row = tl.program_id(0)
    cols = tl.program_id(1) * block + tl.arange(0, block)
    index = tl.load(ids + row).to(tl.int64)
    tl.store(
        out + row.to(tl.int64) * width + cols, tl.load(table + index * width + cols)
    )


class HostTable:
    def __init__(self, tensor):
        self.rows = tensor.to(engine.DTYPE).contiguous().pin_memory()
        self.shape = self.rows.shape
        self.dtype = self.rows.dtype

    def to(self, *args, **kwargs):
        return self

    def lookup(self, ids):
        width = self.shape[1]
        block = min(1024, width)
        flat = ids.reshape(-1)
        out = torch.empty((flat.numel(), width), dtype=self.dtype, device=ids.device)
        if flat.numel():
            _gather_rows[(flat.numel(), width // block)](
                self.rows, flat, out, width=width, block=block
            )
        return out.view(*ids.shape, width)


_embedding = F.embedding


def _tiered_embedding(ids, weight, *args, **kwargs):
    if isinstance(weight, HostTable):
        return weight.lookup(ids)
    return _embedding(ids, weight, *args, **kwargs)


class StreamedBlocks(list):
    def __init__(self, blocks):
        super().__init__(blocks)
        device = blocks[0].qkv_fp8.device
        self.host = []
        for block in blocks:
            self.host.append(
                {name: getattr(block, name).cpu().pin_memory() for name in VIT_STREAMED}
            )
        self.slots = [
            {name: torch.empty_like(getattr(blocks[0], name)) for name in VIT_STREAMED}
            for _ in range(2)
        ]
        for index, block in enumerate(blocks):
            for name in VIT_STREAMED:
                setattr(block, name, self.slots[index % 2][name])
        self.side = torch.cuda.Stream(device=device)
        self.size = sum(
            _bytes(tensor) for weights in self.host for tensor in weights.values()
        )

    def _fetch(self, index, stream):
        with torch.cuda.stream(stream):
            for name, source in self.host[index].items():
                self.slots[index % 2][name].copy_(source, non_blocking=True)
            done = torch.cuda.Event()
            done.record(stream)
        return done

    def __iter__(self):
        main = torch.cuda.current_stream()
        count = len(self)
        self.side.wait_stream(main)
        ready = self._fetch(0, self.side)
        for index in range(count):
            main.wait_event(ready)
            if index + 1 < count:
                self.side.wait_stream(main)
                ready = self._fetch(index + 1, self.side)
            yield list.__getitem__(self, index)
        main.wait_stream(self.side)


NVFP4 = os.environ.get("LUMINE2_TIER_NVFP4", "mlp")
REPLACED = layers.replaced_keys(NVFP4 == "all")


def _load_file(path, device="cpu"):
    tensors = engine.safetensors_load_file(path, device=device)
    if EMBED_KEY in tensors:
        tensors[EMBED_KEY] = HostTable(tensors[EMBED_KEY])
    if NVFP4 != "off":
        for key in [key for key in tensors if REPLACED(key)]:
            tensors[key] = tensors[key][:1].clone()
    return tensors


def _load_weights(path, *args, **kwargs):
    weights = _original_load_weights(path, *args, **kwargs)
    placement = [
        (
            "embed",
            "pinned host memory",
            weights.embed.rows.numel() * weights.embed.rows.element_size(),
        )
    ]
    if NVFP4 != "off":
        size = layers.install(weights, path, NVFP4 == "all")
        placement.append((f"nvfp4 ({NVFP4})", "GPU memory", size))
    if (
        weights.vit is not None
        and os.environ.get("LUMINE2_TIER_VIT", "stream") == "stream"
    ):
        weights.vit.blocks = StreamedBlocks(weights.vit.blocks)
        placement.append(
            (
                "vit blocks",
                "pinned host memory, streamed per block",
                weights.vit.blocks.size,
            )
        )
    gc.collect()
    torch.cuda.empty_cache()
    for name, where, size in placement:
        print(f"[tier] {name}: {_gib(size)} in {where}", flush=True)
    print(f"[tier] GPU weights: {_gib(torch.cuda.memory_allocated())}", flush=True)
    return weights


_original_load_weights = engine.load_weights


def install():
    if os.environ.get("LUMINE2_TIER_FMHA", "f16") == "f16":
        from lumine2_tier import fmha

        fmha.install()
    if os.environ.get("LUMINE2_TIER_VIT_ATTN", "fp8") == "fp8":
        from lumine2_tier import vit

        vit.install()
    engine.safetensors_load_file = engine.load_file
    engine.load_file = _load_file
    engine.load_weights = _load_weights
    F.embedding = _tiered_embedding


def main():
    install()
    from sash import server

    sys.argv[0] = "lumine2_tier"
    server.main()


if __name__ == "__main__":
    main()
