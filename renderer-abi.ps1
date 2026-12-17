# Decode exactly what the engine embeds. Run after shader regeneration.
$ErrorActionPreference='Stop'
. "$PSScriptRoot/shaders/digest.ps1"
Test-ShaderGeneration
$file=Join-Path $PSScriptRoot 'engine/src/gpu/shaders.str'
$out=Join-Path $PSScriptRoot 'build/renderer/abi'
New-Item -ItemType Directory -Force $out | Out-Null
$shader=[IO.File]::ReadAllText($file)
$count=0
$tables=0
$expected = @{
    deform_comp='64 1 1';compact_comp='128 1 1';occlusion_comp='8 8 1'
    cloud_comp='8 8 1';inject_comp='4 4 4';march_comp='8 8 1'
    foam_comp='8 8 1';horizon_comp='8 8 1';probe_comp='64 1 1'
}
$interfaces=[Collections.Generic.List[object]]::new()
function Require-Descriptor([string]$Module,[string]$Asm,[int]$Set,[int]$Binding) {
    foreach ($match in [regex]::Matches($Asm,"OpDecorate (%\w+) DescriptorSet $Set\b")) {
        $var=$match.Groups[1].Value
        if ($Asm -match "OpDecorate $var Binding $Binding\b") {return}
    }
    throw "$Module missing set $Set binding $Binding"
}
foreach ($block in [regex]::Matches($shader,'(?s)up let (\w+): \[(\d+)\]u32 = \[(.*?)\]')) {
    $name=$block.Groups[1].Value
    $path=Join-Path $out "$name.spv"
    $tokens=[regex]::Matches($block.Groups[3].Value,'0x([a-fA-F0-9]{8})')
    if ($tokens.Count -ne [int]$block.Groups[2].Value) { throw "Bad array size in $name" }
    $words=New-Object 'uint32[]' $tokens.Count
    for ($k=0; $k -lt $tokens.Count; $k++) { $words[$k]=[Convert]::ToUInt32($tokens[$k].Groups[1].Value,16) }
    if ($words[1] -ne 0x00010600) { throw "Unexpected SPIR-V target for $name, expected 1.6" }
    $bytes=New-Object 'byte[]' ($tokens.Count*4)
    [Buffer]::BlockCopy($words,0,$bytes,0,$bytes.Length)
    [IO.File]::WriteAllBytes($path,$bytes)
    & spirv-val --target-env vulkan1.3 $path
    if ($LASTEXITCODE) { throw "SPIR-V validation failed for $name" }
    $text=(& spirv-dis $path) -join "`n"
    if ($LASTEXITCODE) { throw "Failed to disassemble $name" }
    # Keep this list aligned with device creation. Geometry is optional
    # and limited to the explicitly gated primitive-ID experiment.
    foreach ($cap in [regex]::Matches($text,'OpCapability (\w+)')) {
        $feature=$cap.Groups[1].Value
        # Descriptor indexing (runtime arrays) is required at device creation: the material maps
        # are one bindless table (shaders/maps.glsl).
        if ($feature -in 'Shader','ImageQuery','DemoteToHelperInvocation','DemoteToHelperInvocationEXT','RuntimeDescriptorArray',
            'ShaderNonUniform','ShaderNonUniformEXT','SampledImageArrayNonUniformIndexing','SampledImageArrayNonUniformIndexingEXT','DrawParameters') {continue}
        if ($feature -eq 'Geometry' -and $name -eq 'ids_frag') {continue}
        throw "Review the feature chain for $name before using $feature"
    }
    if ($text -match 'OpDecorate (%\w+) Binding 7\b') {
        $id=$Matches[1]
        if ($text -notmatch "OpDecorate $id DescriptorSet 0\b" -or
            $text -notmatch 'OpDecorate %_runtimearr_v4float ArrayStride 16\b' -or
            $text -notmatch 'OpTypeStruct %_runtimearr_v4float\b') { throw "Bad material layout in $name" }
        $tables++
    } elseif ($name -in 'mesh_frag','hybrid_frag','hybrid_coated_frag','hybrid_isotropic_frag','hybrid_stack_frag','hybrid_advanced_frag') {
        throw "Missing material table in $name"
    }
    if ($text -match 'OpTypeRuntimeArray %v4uint' -and $text -notmatch 'OpMemberDecorate %\w+ 22 Offset 118720\b') {
        throw "Unexpected cluster mask offset in $name"
    }
    if ($expected.ContainsKey($name)) {
        $size=$expected[$name]
        if ($text -notmatch "OpExecutionMode %\w+ LocalSize $size\b") {throw "$name local size must be $size"}
        Require-Descriptor $name $text 0 1
        if ($name -in 'deform_comp','occlusion_comp','foam_comp') {Require-Descriptor $name $text 0 0}
        if ($name -eq 'inject_comp') {Require-Descriptor $name $text 0 2}
        if ($name -eq 'horizon_comp') {Require-Descriptor $name $text 0 6}
        if ($name -eq 'deform_comp' -and
            ($text -notmatch 'OpMemberDecorate %\w+ 3 Offset 12\b' -or
             $text -notmatch 'OpDecorate %\w+ ArrayStride 4\b')) {throw 'Deformation push or scalar stride mismatch'}
    }
    if ($name -in 'hybrid_cutout_frag','exterior_cutout_frag','depth_frag') {
        Require-Descriptor $name $text 1 0
        if ($text -match 'OpExecutionMode %\w+ EarlyFragmentTests' -or
            $text -notmatch 'Op(Kill|DemoteToHelperInvocation(EXT)?)\b' -or $text -notmatch 'OpImageSampleExplicitLod .* Grad ') {
            throw "Late, gradient-matched alpha test required in $name"
        }
    }
    if ($name -in 'hybrid_stack_frag','exterior_stack_frag' -and $text -notmatch 'OpExecutionMode %\w+ EarlyFragmentTests') {
        throw "Expected early depth for opaque stacks"
    }
    if ($name -eq 'forward_material_frag') {
        Require-Descriptor $name $text 1 0
        if ($text -match 'OpDecorate %\w+ Binding 7\b') {throw 'Single material path depends on layer storage'}
    }
    if ($name -eq 'ocean_frag') {foreach ($b in 0,1,2,3,8,9,10) {Require-Descriptor $name $text 0 $b}}
    if ($name -eq 'reconstruct_frag') {
        foreach ($set in 0..3) {Require-Descriptor $name $text $set 0}
        if ($text -notmatch 'OpMemberDecorate %\w+ 1 Offset 16\b') {throw 'Reconstruction push size mismatch'}
    }
    $interfaces.Add([pscustomobject]@{name=$name;bytes=$bytes.Length;hash=(Get-FileHash $path).Hash})
    $count++
}
foreach ($required in (@($expected.Keys)+@('reconstruct_frag','hybrid_scalar_frag','hybrid_exterior_frag','hybrid_optical_frag','hybrid_cutout_frag','hybrid_stack_frag','depth_frag','forward_material_frag'))) {
    if ($required -notin $interfaces.name) {throw "Missing shader $required"}
}
$interfaces | Export-Csv "$out/modules.csv"
if ($tables -lt 6) { throw 'Required material stages absent' }
Write-Host "Validated $count embedded modules and $tables material interfaces"
