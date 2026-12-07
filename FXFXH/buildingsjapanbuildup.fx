// ============================================================================
// buildingsjapanbuildup.fx - 帝国纳米建造动画（免贴图纯代码扫描线裁剪与亮边）
// ============================================================================

#define CUSTOM_PS_MATERIAL_HOOK

void ModifyMaterialPS(
    float4 mainTexUV, float vAlpha, float3 worldPE, float2 vPos, inout float3 N, float3 V, float time,
    inout float3 baseColor, inout float sm, inout float metalness,
    inout float3 extra_glow, inout float3 extra_cavity, inout float extra_alpha)
{
    float scanline  = 1.0 - vAlpha;
    float buildMask = (mainTexUV.y > scanline) ? 1.0 : 0.0;
    float edgeGlow  = saturate(1.0 - abs(mainTexUV.y - scanline) * 64.0);
    extra_alpha    *= buildMask;
    extra_glow     += float3(0.3, 1.5, 0.5) * edgeGlow;
    extra_cavity   *= (1.0 - edgeGlow);
}

#ifndef _3DSMAX_

#define CUSTOM_SHADOW_ALPHA_HOOK

void ModifyShadowAlphaPS(float4 mainTexUV, float vAlpha, inout float extra_alpha)
{
    extra_alpha *= (mainTexUV.y > (1.0 - vAlpha)) ? 1.0 : 0.0;
}

#define CUSTOM_PS_M_HOOK

void ModifyMaterialPS_M(
    float4 mainTexUV, float vAlpha,
    inout float3 baseColor, inout float3 extra_glow, inout float extra_alpha)
{
    float scanline  = 1.0 - vAlpha;
    float edgeGlow  = saturate(1.0 - abs(mainTexUV.y - scanline) * 64.0);
    extra_alpha    *= (mainTexUV.y > scanline) ? 1.0 : 0.0;
    extra_glow     += float3(0.3, 1.5, 0.5) * edgeGlow;
}

#endif // _3DSMAX_

#define SPECIAL_SAS_HEADER
#include "PBRobj.fxh"

int _SasGlobal : SasGlobal
<
    int3 SasVersion = int3(1, 0, 0);
    string UIWidget = "None";
    int MaxSupportedInstancingMode = 1;
    int MaxLocalLights = 8;
> = 0;

#ifndef _3DSMAX_

int VSchooserExpr()
{
    return clamp(NumJointsPerVertex, 0, 1);
}

VertexShader VS_H_Array[2] = {
    compile vs_3_0 VS_H_Unified(0),
    compile vs_3_0 VS_H_Unified(1),
};

VertexShader VS_M_Array[2] = {
    compile vs_3_0 VS_M_Unified(0),
    compile vs_3_0 VS_M_Unified(1),
};

VertexShader VS_Shadow_Array[2] = {
    compile vs_2_0 VS_ShadowMaker_Unified(0),
    compile vs_2_0 VS_ShadowMaker_Unified(1),
};

int SMPSchooserExpr()
{
    return (AlphaTestEnable) ? 1 : 0;
}

PixelShader PS_Shadow_Array[2] = {
    compile ps_2_0 PS_ShadowMaker_NoAlphaTest(),
    compile ps_2_0 PS_ShadowMaker_AlphaTest(),
};

technique Default
{
    pass p0
    <string ExpressionEvaluator = "Objects";>
    {
        VertexShader     = VS_H_Array[ VSchooserExpr() ];
        PixelShader      = compile ps_3_0 PS_H_UNIFIED();
        ZEnable          = 1;
        ZFunc            = D3DCMP_LESSEQUAL;
        ZWriteEnable     = 1;
        CullMode         = D3DCULL_CW;
        SrcBlend         = D3DBLEND_SRCALPHA;
        DestBlend        = D3DBLEND_INVSRCALPHA;
        AlphaFunc        = D3DCMP_GREATEREQUAL;
        AlphaRef         = 96;
    }
}

technique Default_M
{
    pass p0
    <string ExpressionEvaluator = "Objects";>
    {
        VertexShader     = VS_M_Array[ VSchooserExpr() ];
        PixelShader      = compile ps_3_0 PS_M_UNIFIED();
        ZEnable          = 1;
        ZFunc            = D3DCMP_LESSEQUAL;
        ZWriteEnable     = 1;
        CullMode         = D3DCULL_CW;
        SrcBlend         = D3DBLEND_SRCALPHA;
        DestBlend        = D3DBLEND_INVSRCALPHA;
        AlphaFunc        = D3DCMP_GREATEREQUAL;
        AlphaRef         = 96;
    }
}

technique _CreateShadowMap
{
    pass p0
    {
        VertexShader     = VS_Shadow_Array[ VSchooserExpr() ];
        PixelShader      = PS_Shadow_Array[ SMPSchooserExpr() ];
        ZEnable          = 1;
        ZFunc            = D3DCMP_LESSEQUAL;
        ZWriteEnable     = 1;
        CullMode         = D3DCULL_CW;
        AlphaBlendEnable = 0;
        AlphaTestEnable  = 0;
    }
}

#endif // _3DSMAX_
