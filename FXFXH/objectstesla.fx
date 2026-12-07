// ============================================================================
// objectstesla.fx - 磁暴电击特效（独立非 PBR、纯自发光、双 Pass 实体+外扩电弧线框）
// ============================================================================

#include "VFX_OBJECTS_COMMON.FXH"

// ----------------------------------------------------------------------------
// 顶点与像素结构（均不输出法线至 PS；VS_Wire 仅在 VS 内部用法线做外扩抖动）
// ----------------------------------------------------------------------------
struct VS_Tesla_output
{
    float4 Position  : POSITION;
    float3 WorldPE   : TEXCOORD0;
    float2 MainTexUV : TEXCOORD1;
    float2 FogUV     : TEXCOORD2;
};

struct PS_Tesla_input
{
    float3 WorldPE   : TEXCOORD0;
    float2 MainTexUV : TEXCOORD1;
    float2 FogUV     : TEXCOORD2;
};

VS_Tesla_output VS_Solid(VS_VFX_input i, uniform int BonePerVertex)
{
    VS_Tesla_output o;
    float3 worldP;
    float  vAlpha;
    TransformVFXPosition(i, BonePerVertex, worldP, vAlpha);

    o.Position  = mul(float4(worldP, 1.0), getVPmatrix());
    o.WorldPE   = worldP - getEYEpos();
    o.MainTexUV = i.texcoord.xy;
    o.FogUV     = getWarfogUV(float4(worldP, 1.0));
    return o;
}

VS_Tesla_output VS_Wire(VS_VFX_input i, uniform int BonePerVertex)
{
    VS_Tesla_output o;
    float3 worldP;
    float3 worldN;
    float  vAlpha;
    TransformVFXPosNormal(i, BonePerVertex, worldP, worldN, vAlpha);

    // 沿法线微外扩并随时间与空间位置高频电弧抖动
    float jitter = primeRandom(Time * 10.0 + worldP.x * 0.13 + worldP.y * 0.17);
    worldP      += worldN * (0.30 + 0.30 * jitter);

    o.Position  = mul(float4(worldP, 1.0), getVPmatrix());
    o.WorldPE   = worldP - getEYEpos();
    o.MainTexUV = i.texcoord.xy;
    o.FogUV     = getWarfogUV(float4(worldP, 1.0));
    return o;
}

float4 PS_Solid(PS_Tesla_input i) : COLOR
{
    float  fresnel = vfxFacetFresnelCheap(i.WorldPE);
    float3 worldP  = i.WorldPE + getEYEpos();

    float  arcRand = primeRandom(Time * 6.0 + fresnel * 3.0 + dot(worldP.xy, 0.1));
    float  wave    = abs(frac(Time * 2.5 + i.MainTexUV.x * 2.0 + i.MainTexUV.y * 3.0) * 2.0 - 1.0);
    float  spark   = saturate(arcRand + fresnel - 0.55);

    float3 color = float3(0.02, 0.06, 0.22)
                 + float3(0.20, 0.55, 2.00) * (spark + wave * 0.35 * fresnel)
                 + float3(0.85, 0.95, 1.60) * pow(spark * wave, 2.0);

#ifndef _3DSMAX_
    color *= tex2D(ShroudTextureSampler, i.FogUV).rgb;
#endif
    color *= TintColor;

#ifdef _3DSMAX_
    if (PV_SRGB) { color = sqrt(saturate(color)); }
#endif
    return float4(color, 1.0);
}

float4 PS_Wire(PS_Tesla_input i) : COLOR
{
    float  fresnel = vfxFacetFresnelCheap(i.WorldPE);
    float3 worldP  = i.WorldPE + getEYEpos();
    float  flicker = 0.35 + 0.65 * primeRandom(Time * 14.0 + worldP.z * 0.2);

    float3 color = float3(0.45, 0.85, 2.40) * flicker * (0.45 + 0.55 * fresnel);

#ifndef _3DSMAX_
    color *= tex2D(ShroudTextureSampler, i.FogUV).rgb;
#endif
    color *= TintColor;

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
        ZWriteEnable     = 1;
        CullMode         = D3DCULL_CW;
        AlphaBlendEnable = 0;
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
        ZWriteEnable     = 1;
        CullMode         = D3DCULL_CW;
        AlphaBlendEnable = 0;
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
        ZWriteEnable     = 1;
        CullMode         = D3DCULL_CW;
        AlphaBlendEnable = 0;
        AlphaTestEnable  = 0;
    }
}

technique _CreateShadowMap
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
