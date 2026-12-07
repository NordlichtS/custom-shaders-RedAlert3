// ============================================================================
// ObjectsFormationPreview.fx - 阵型预览全息特效（独立非 PBR、双 Pass 实体+外扩线框）
// ============================================================================

#define SPECIAL_SAS_HEADER
#include "VFX_OBJECTS_COMMON.FXH"

int _SasGlobal : SasGlobal
<
    int3 SasVersion = int3(1, 0, 0);
    string UIWidget = "None";
    int MaxSupportedInstancingMode = 1;
    int MaxLocalLights = 0;
    string RenderBin = "StaticSort1";
> = 0;

// ----------------------------------------------------------------------------
// 顶点与像素结构（均不输出法线至 PS；VS_Wire 仅在 VS 内部用法线做外扩）
// ----------------------------------------------------------------------------
struct VS_Holo_output
{
    float4 Position : POSITION;
    float3 WorldPE  : TEXCOORD0;
    float  Valpha   : TEXCOORD1;
};

struct PS_Holo_input
{
    float3 WorldPE  : TEXCOORD0;
    float  Valpha   : TEXCOORD1;
    float2 vpos     : VPOS;
};

VS_Holo_output VS_Solid(VS_VFX_input i, uniform int BonePerVertex)
{
    VS_Holo_output o;
    float3 worldP;
    float  vAlpha;
    TransformVFXPosition(i, BonePerVertex, worldP, vAlpha);

    o.Position = mul(float4(worldP, 1.0), getVPmatrix());
    o.WorldPE  = worldP - getEYEpos();
    o.Valpha   = vAlpha;
    return o;
}

VS_Holo_output VS_Wire(VS_VFX_input i, uniform int BonePerVertex)
{
    VS_Holo_output o;
    float3 worldP;
    float3 worldN;
    float  vAlpha;
    TransformVFXPosNormal(i, BonePerVertex, worldP, worldN, vAlpha);

    worldP += worldN * 0.25;

    o.Position = mul(float4(worldP, 1.0), getVPmatrix());
    o.WorldPE  = worldP - getEYEpos();
    o.Valpha   = vAlpha;
    return o;
}

float4 PS_Solid(PS_Holo_input i) : COLOR
{
    float  fresnel  = vfxFacetFresnelCheap(i.WorldPE);
    float3 worldP   = i.WorldPE + getEYEpos();
    float  grid     = vfxGrid3D(worldP, 4.0);
    float  scanline = pow(frac(worldP.z * 0.03125 - Time), 8.0);
    float3 baseCol  = (HasRecolorColors) ? RecolorColor : float3(0.05, 0.90, 0.35);

    float3 color = lerp(baseCol, 1.0, fresnel * 0.6 + scanline * 0.4);
    float  alpha = saturate(OpacityOverride * i.Valpha * (0.25 + 0.55 * fresnel + 0.25 * (1.0 - grid)));

#ifdef _3DSMAX_
    if (PV_SRGB) { color = sqrt(saturate(color)); }
#endif
    return float4(color, alpha);
}

float4 PS_Wire(PS_Holo_input i) : COLOR
{
    float  fresnel = vfxFacetFresnelCheap(i.WorldPE);
    float  scan    = 0.55 + 0.45 * frac(i.vpos.y * 0.25 - Time * 2.0);
    float3 baseCol = (HasRecolorColors) ? RecolorColor : float3(0.10, 1.00, 0.45);
    float3 color   = baseCol * scan * (0.45 + 0.75 * fresnel) * (OpacityOverride * i.Valpha);

#ifdef _3DSMAX_
    if (PV_SRGB) { color = sqrt(saturate(color)); }
#endif
    return float4(color, 1.0);
}

// ----------------------------------------------------------------------------
// Techniques
// ----------------------------------------------------------------------------
#ifdef _3DSMAX_

technique MAXPREV
{
    pass p0
    {
        FillMode         = SOLID;
        VertexShader     = compile vs_3_0 VS_Solid(-1);
        PixelShader      = compile ps_3_0 PS_Solid();
        ZEnable          = 1;
        ZFunc            = D3DCMP_LESSEQUAL;
        ZWriteEnable     = 0;
        CullMode         = D3DCULL_CW;
        AlphaBlendEnable = 1;
        SrcBlend         = D3DBLEND_SRCALPHA;
        DestBlend        = D3DBLEND_INVSRCALPHA;
        AlphaTestEnable  = 0;
    }
    pass p1
    {
        FillMode         = WIREFRAME;
        VertexShader     = compile vs_3_0 VS_Wire(-1);
        PixelShader      = compile ps_3_0 PS_Wire();
        ZEnable          = 1;
        ZFunc            = D3DCMP_LESSEQUAL;
        ZWriteEnable     = 0;
        CullMode         = D3DCULL_CW;
        AlphaBlendEnable = 1;
        SrcBlend         = D3DBLEND_ONE;
        DestBlend        = D3DBLEND_ONE;
        AlphaTestEnable  = 0;
    }
}

#else // _3DSMAX_

int VSchooserExpr()
{
    return clamp(NumJointsPerVertex, 0, 2);
}

VertexShader VS_Solid_Array[3] = {
    compile vs_3_0 VS_Solid(0),
    compile vs_3_0 VS_Solid(1),
    compile vs_3_0 VS_Solid(2),
};

VertexShader VS_Wire_Array[3] = {
    compile vs_3_0 VS_Wire(0),
    compile vs_3_0 VS_Wire(1),
    compile vs_3_0 VS_Wire(2),
};

technique Default
{
    pass p0
    {
        FillMode         = SOLID;
        VertexShader     = VS_Solid_Array[ VSchooserExpr() ];
        PixelShader      = compile ps_3_0 PS_Solid();
        ZEnable          = 1;
        ZFunc            = D3DCMP_LESSEQUAL;
        ZWriteEnable     = 0;
        CullMode         = D3DCULL_CW;
        AlphaBlendEnable = 1;
        SrcBlend         = D3DBLEND_SRCALPHA;
        DestBlend        = D3DBLEND_INVSRCALPHA;
        AlphaTestEnable  = 0;
    }
    pass p1
    {
        FillMode         = WIREFRAME;
        VertexShader     = VS_Wire_Array[ VSchooserExpr() ];
        PixelShader      = compile ps_3_0 PS_Wire();
        ZEnable          = 1;
        ZFunc            = D3DCMP_LESSEQUAL;
        ZWriteEnable     = 0;
        CullMode         = D3DCULL_CW;
        AlphaBlendEnable = 1;
        SrcBlend         = D3DBLEND_ONE;
        DestBlend        = D3DBLEND_ONE;
        AlphaTestEnable  = 0;
    }
}

technique Default_M
{
    pass p0
    {
        FillMode         = SOLID;
        VertexShader     = VS_Solid_Array[ VSchooserExpr() ];
        PixelShader      = compile ps_3_0 PS_Solid();
        ZEnable          = 1;
        ZFunc            = D3DCMP_LESSEQUAL;
        ZWriteEnable     = 0;
        CullMode         = D3DCULL_CW;
        AlphaBlendEnable = 1;
        SrcBlend         = D3DBLEND_SRCALPHA;
        DestBlend        = D3DBLEND_INVSRCALPHA;
        AlphaTestEnable  = 0;
    }
}

technique _CreateDepthMap
{
    pass p0
    {
        VertexShader     = VS_VFX_Depth_Array[ VFX_DepthVSChooser() ];
        PixelShader      = compile ps_2_0 PS_VFX_Depth();
        ZEnable          = 1;
        ZFunc            = D3DCMP_LESSEQUAL;
        ZWriteEnable     = 1;
        CullMode         = D3DCULL_CW;
        AlphaBlendEnable = 0;
        AlphaTestEnable  = 0;
    }
}

#endif // _3DSMAX_
