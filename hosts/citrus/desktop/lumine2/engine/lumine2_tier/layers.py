from pathlib import Path

import torch
from lumine2_tier import nvfp4
from safetensors import safe_open
from sash import engine

_original_layer_decode = engine.layer_decode
_original_prefill_step = engine._layer_prefill_step
_original_fp8w_bf16a_gemm = engine.fp8w_bf16a_gemm
_original_fp8_linear_or_raw = engine._fp8_linear_or_raw

LAYER_PREFIX = "model.language_model.layers."
MLP_KEYS = ("mlp.gate_proj", "mlp.up_proj", "mlp.down_proj")
PROJECTION_KEYS = (
    "self_attn.q_proj",
    "self_attn.k_proj",
    "self_attn.v_proj",
    "self_attn.o_proj",
    "linear_attn.in_proj_qkv",
    "linear_attn.in_proj_z",
    "linear_attn.in_proj_b",
    "linear_attn.in_proj_a",
    "linear_attn.out_proj",
)


class Checkpoint:
    def __init__(self, path):
        self.files = {}
        for shard in sorted(Path(path).glob("*.safetensors")):
            handle = safe_open(shard, framework="pt", device="cpu")
            self.files.update(dict.fromkeys(handle.keys(), handle))

    def tensor(self, key):
        return self.files[key].get_tensor(key).to(engine.DEVICE, engine.DTYPE)

    def quantize(self, prefix, *names):
        weight = torch.cat([self.tensor(f"{prefix}{name}.weight") for name in names])
        return nvfp4.quantize_weight(weight)


def replaced_keys(projections):
    keys = MLP_KEYS + (PROJECTION_KEYS if projections else ())
    return lambda key: (
        key.startswith(LAYER_PREFIX) and any(f".{name}.weight" in key for name in keys)
    )


def quantize_layer(layer, checkpoint, index, projections):
    prefix = f"{LAYER_PREFIX}{index}."
    layer.gateup4 = checkpoint.quantize(prefix, "mlp.gate_proj", "mlp.up_proj")
    layer.down4 = checkpoint.quantize(prefix, "mlp.down_proj")
    layer.gateup_fp8 = layer.down_fp8 = None
    weights = [layer.gateup4, layer.down4]
    if projections and index in engine.ATTN_LAYERS:
        layer.qkv_fp8 = checkpoint.quantize(
            prefix, "self_attn.q_proj", "self_attn.k_proj", "self_attn.v_proj"
        )
        layer.o_fp8 = checkpoint.quantize(prefix, "self_attn.o_proj")
        weights += [layer.qkv_fp8, layer.o_fp8]
    elif projections:
        names = ("in_proj_qkv", "in_proj_z", "in_proj_b")
        rows = [
            checkpoint.files[f"{prefix}linear_attn.{n}.weight"]
            .get_slice(f"{prefix}linear_attn.{n}.weight")
            .get_shape()[0]
            for n in names
        ]
        layer.in_split = tuple(rows)
        layer.in_fp8 = checkpoint.quantize(
            prefix, *(f"linear_attn.{n}" for n in names + ("in_proj_a",))
        )
        layer.out_fp8 = checkpoint.quantize(prefix, "linear_attn.out_proj")
        weights += [layer.in_fp8, layer.out_fp8]
    return sum(weight.nbytes() for weight in weights)


def fp8w_bf16a_gemm(x, weight, scale):
    if isinstance(weight, nvfp4.Weight):
        return nvfp4.linear(x, weight)
    return _original_fp8w_bf16a_gemm(x, weight, scale)


def fp8_linear_or_raw(x, scale_a, weight, scale_w, raw_ok=False):
    if not isinstance(weight, nvfp4.Weight):
        return _original_fp8_linear_or_raw(x, scale_a, weight, scale_w, raw_ok)
    if scale_a is not None:
        rows = x.reshape(-1, x.shape[-1]).float() * scale_a.reshape(-1, 1)
        x = rows.to(engine.DTYPE).view(x.shape)
    return nvfp4.linear(x, weight)


def _mlp(h, layer):
    gate, up = nvfp4.linear(h, layer.gateup4).chunk(2, dim=-1)
    return nvfp4.linear(engine.fused_silu_mul_bf16(gate, up), layer.down4)


def layer_decode(x, prev_down, lw, ex, i, cos, sin):
    if getattr(lw, "gateup4", None) is None:
        return _original_layer_decode(x, prev_down, lw, ex, i, cos, sin)
    if prev_down is None:
        h = engine.gemma_rms_norm(x, lw.norm1)
    else:
        h = engine.fused_add_gemma_rms_norm(x, prev_down, lw.norm1)
    if i in engine.ATTN_LAYERS:
        h = engine.attn_decode(h, lw, ex, i, cos, sin)
    else:
        h = engine.dn_decode_spec_t4(h, lw, ex, i)
    h2 = engine.fused_add_gemma_rms_norm(x, h, lw.norm2)
    return x, _mlp(h2, lw)


def _input_projection(lw, i):
    return lw.qkv_fp8 if i in engine.ATTN_LAYERS else lw.in_fp8


def layer_prefill_step(
    x, prev_down, prev_sa, prev_sb, lw, ex, i, rope_cos, rope_sin, kv_start, defer_down
):
    if getattr(lw, "gateup4", None) is None:
        return _original_prefill_step(
            x,
            prev_down,
            prev_sa,
            prev_sb,
            lw,
            ex,
            i,
            rope_cos,
            rope_sin,
            kv_start,
            defer_down,
        )
    if isinstance(_input_projection(lw, i), nvfp4.Weight):
        h, sa = (
            (
                engine.gemma_rms_norm(x, lw.norm1)
                if prev_down is None
                else engine.fused_add_gemma_rms_norm(x, prev_down, lw.norm1)
            ),
            None,
        )
    elif prev_down is None:
        h, sa = engine.fused_rms_norm_fp8(x, lw.norm1)
    else:
        h, sa = engine.fused_add_rms_norm_fp8(x, prev_down, lw.norm1)
    if i in engine.ATTN_LAYERS:
        h_res = engine.attn_prefill(h, sa, lw, ex, i, rope_cos, rope_sin, kv_start)
    else:
        h_res = engine.dn_prefill(h, sa, lw, ex, i)
    h2 = engine.fused_add_gemma_rms_norm(x, h_res, lw.norm2)
    down = _mlp(h2, lw)
    return (down, None, None) if defer_down else x + down


def install(weights, model_path, projections):
    checkpoint = Checkpoint(model_path)
    size = sum(
        quantize_layer(layer, checkpoint, index, projections)
        for index, layer in enumerate(weights.layers)
    )
    engine.layer_decode = layer_decode
    engine._layer_prefill_step = layer_prefill_step
    engine.fp8w_bf16a_gemm = fp8w_bf16a_gemm
    engine._fp8_linear_or_raw = fp8_linear_or_raw
    return size
