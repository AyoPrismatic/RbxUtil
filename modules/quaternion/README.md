# Quaternion

Immutable quaternions for Roblox Luau. Use them to interpolate orientations, rotate vectors and build CFrames for cameras, animation or moving objects. The shared module has no dependencies.

AyoPrismatic maintains this independent, AI-assisted fork of [Stephen Leitnick’s Quaternion](https://github.com/Sleitnick/RbxUtil/tree/f0f299652f658f8b0b01621fefd1314fefe4f67e/modules/quaternion). The upstream author has no affiliation with this fork and has not endorsed it.

## Install with Wally

```toml
[dependencies]
Quaternion = "ayoprismatic/quaternion@1.0.2"
```

Run `wally install`. With `Packages` mounted in `ReplicatedStorage`, the following example turns a camera halfway toward a 90-degree yaw while keeping its position.

```luau
--!strict
--!optimize 2
local Quaternion = require(game:GetService("ReplicatedStorage").Packages.Quaternion)

local function turnCamera(start: CFrame): CFrame
    local from = Quaternion.cframe(start)
    local target = Quaternion.axisAngle(Vector3.yAxis, math.pi / 2)
    return from:Slerp(target, 0.5):ToCFrame(start.Position)
end
```

## Using the API

- Angles are in radians. Supply a unit axis to `axisAngle` and a unit quaternion to `new(x, y, z, w)`.
- Use `a * b` to compose rotations and `a * direction` to rotate a Vector3.
- `a:Slerp(b, t)` takes the short arc. At `t = 1` it can return `-b`, which represents the same orientation as `b`.
- `a:RotateTowards(b, step)` preserves 0.2.3 extrapolation. Use `math.min(step, a:Angle(b))` for a nonnegative step that stops at the target.
- Values are frozen. An unchanged result may reuse an input. Compare components or orientations instead of relying on distinct table identities.

See the [upstream API](https://sleitnick.github.io/RbxUtil/api/Quaternion) and [fork changes](CHANGELOG.md).

## Verification

From this folder in a full [fork checkout](https://github.com/AyoPrismatic/RbxUtil/tree/main/modules/quaternion), run `lune run test/spec` and `lune run test/bench` with Lune 0.11.1. Both load the original source from Git history. The benchmark reports median nanoseconds per operation across nine alternating runs. Its Roblox datatype bindings have different costs from Studio.

Add `--codegen` to either command to compare the same fork source with Lune code generation off and on. For example, `lune run test/bench --codegen` measures the annotated functions. Run Luau LSP with Roblox definitions on `init.luau` and `test/operators.luau` to check the inferred operator and `:mul()` result types.
