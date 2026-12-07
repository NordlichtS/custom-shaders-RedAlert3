// ============================================================================
// objectsgeneric.fx - 通用/中立物体（禁用阵营色、地面类 RenderBin、禁用阴影 AlphaTest）
// ============================================================================

#define FORBID_FACTION_COLOR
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
        PixelShader      = compile ps_2_0 PS_ShadowMaker_NoAlphaTest();
        ZEnable          = 1;
        ZFunc            = D3DCMP_LESSEQUAL;
        ZWriteEnable     = 1;
        CullMode         = D3DCULL_CW;
        AlphaBlendEnable = 0;
        AlphaTestEnable  = 0;
    }
}

#endif // _3DSMAX_
