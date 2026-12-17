# Strata3D 2.3 preflight

15 December 2026 · [Worklist](WORKLIST_23.md) · [2.2 measurements and limits](R22_RESULTS.md)

These are observations from the two local working trees before implementation. The following four cases were reproduced separately from the existing passing suites. Turn them into permanent failing regressions as the first change. No production fixes are implied.

## Four failures

### A1 · Retained water-only submission

Use the two-device [Scene Lab](../../tools/src/scene_lab.str) fixture. A minimal reproduction needs one 12×20 sphere at the origin, asset 7 part 0, one retained row, 320×180 single-sample Vulkan and eye (0, 1.4, −6). On each frame call `begin`, [features.apply](../src/render/features.str), [Library.submit](../src/render/scene.str), then `finish`. Each row below reuses the same renderer and outdoor state. Vulkan synchronization validation was enabled.

| Sky | Water | apply | submit | failed_gpu |
|---|---|---|---|---|
| Off | Off | true | true | false |
| On | Off | true | true | false |
| Off | On | true | **false** | false |
| On | On | true | true | false |

[The outdoor system](../src/render/outdoors.str) can emit the ocean without a sky dome. The library assumes every nonempty prefix starts with sky. It also assigns reserved history IDs by offset. Merely removing the guard would make water inherit the sky ID on a switch. Give each semantic role a stable ID, validate the actual prefix and reject unrelated draws. Exercise both orders, TAA on/off, a cut, alternate views and a deliberately invalid prefix. Compare colour, HDR, motion, depth and rejection. The existing immediate switch test in [Effects Lab](../../tools/src/effects_lab.str) exercises a different path.

### A2 · Cancelled upload recorded as resident

From a new renderer with zero meshes and the same scene, open `g.begin_uploads()`. Call `library.prepare`, cancel and end the outer transaction, retry prepare, then begin and submit using that same library.

```text
prepare=true outer_commit=false retry=true library_loaded=1 resident_count=0
retry submit=false gpu_failed=false
```

[Library.bind](../src/render/scene.str) advances its cursor on inner close. [Gpu.end_uploads](../src/gpu/vulkan.str) only flushes at depth zero. Track provisional and committed generations separately or explicitly defer new library uploads inside an open transaction. A rolled-back ID can be reused for an unrelated mesh. Test this by allocating a visibly different mesh in the same slot before retrying. Existing valid bindings must remain usable on failure. Check successful nesting, cancellation, budget refusal, device replacement, late reader and retry without a world edit.

### A3 · Missing glTF inverse bind

In Strata, pass `kit.anim.interchange.import_gltf_rig` a single root with translation (2, 0, 0), skin joints [0] and an empty `inv_binds_col`. Read `rig.skin_inv_binds.ptr[0].m[3]`. Observed −2. The glTF default requires 0 because the missing matrices are identity. See [Khronos glTF 2.0, Skins](https://github.com/KhronosGroup/glTF/blob/main/specification/2.0/Specification.adoc#skins-overview).

The adapter delegates to the general rig builder, which derives a rest inverse. That is useful for authored rigs. Retain that behavior for those callers. Make the file-format default explicit at the decoded glTF boundary, audit existing callers, reject a present but short accessor, and test absent, explicit identity, explicit nonidentity and duplicate joints. Verify final deformed positions with a nonidentity mesh transform so two incorrect conversions cannot cancel unnoticed.

### A4 · Morph bound misses a sheared vertex

In `kit.anim.skin` use one default `SkinVertex` at the origin with joint 0 weight 1, one target delta (0.6, 0.8, 0) of weight 1 and one identity matrix with row-major `m[1] = 1` and `m[5] = 0.1`. Pass stride 1, one sampled pose, maximum target weight 1 and margin 0. Compare `compute_conservative_bounds` against `deform_mesh`.

```text
shear maxX=1.00498756211209 x=1.4 contains=false
```

The maximum column length used as a radius multiplier is insufficient for this transform. For a sampled pose and vertex, compute the blended linear transform L and accumulate component-wise `abs(L * delta[t]) * maxAbsWeight[t]` about the transformed base position. Alternatively prove an enclosing norm bound. Test negative weights for morphs, valid normalized multi-joint blends, shear, reflections and zero scale. A bound over sampled poses alone gives no guarantee between samples. For continuous motion use current evaluated bounds or a proven swept enclosure before rejecting visibility. Include a rotating limb that reaches outside both endpoint boxes.

## Reusable kit baseline

Strata 1.7.0. Ran 28 selected suites uncached on both compiler backends, 98 tests passed per backend. The two new animation counterexamples above are additional probes. No new graphics performance data was collected. Reproduce from Strata3D with `STRATA_HOME` set to the selected checkout.

```powershell
$compiler = Join-Path $env:STRATA_HOME 'target/release/strata.exe'
Push-Location $env:STRATA_HOME
try {
    $cases = Get-ChildItem tests -File -Name | Where-Object {
        $_ -match '^(anim_.+|texture_bake|openpbr_.+|procgen|random|vk|jobs_parallel|jobs_delivery|media_ext|ui_draw|ui_virtual|slug)\.str$'
    }
    if ($cases.Count -lt 28) { throw 'Missing baseline suites' }
    foreach ($case in $cases) {
        & $compiler test "tests/$case" --both --no-cache
        if ($LASTEXITCODE) { throw $case }
    }
} finally { Pop-Location }
```

| Group | Files | Tests per backend |
|---|---:|---:|
| Animation | 11 | 23 |
| OpenPBR | 7 | 24 |
| Jobs delivery and parallel | 2 | 18 |
| Media and texture baking | 2 | 10 |
| Procgen and keyed randomness | 2 | 8 |
| UI drawing, virtual lists and Slug | 3 | 11 |
| Vulkan bindings | 1 | 4 |

The Strata working tree had no tracked entries under `kit/openpbr` or `kit/texture`. Their seven OpenPBR suites and `tests/texture_bake.str` were untracked too. Strata3D also has local engine sources outside the recorded Git revision. Record actual input hashes and confirm a staged source-only snapshot builds before relying on a commit ID. Do not publish either repository as part of this worklist.

## Release verification

The table above describes the baseline. `./renderer-check.ps1 -EngineOnly
-StaticOnly` runs 33 [kit suites](r23/after/suites.csv), including all
eight OpenPBR files, all 11 animation files, `texture_pages`,
`texture_cutout`, `procgen_cells` and `procgen_density`. It also runs
the native workspace suite, explicit two-mode layer checks and renderer
tests, the pilot checks, and the headless importer and cooker. Drop
`-StaticOnly` and add `-Endurance` to include synchronization validation,
the district, Study, the numerical sequence gate and two long cycles.
Keep latency measurements in a fresh shell without validation. See
[the release procedure](R23_RESULTS.md#q1--reproduction).

