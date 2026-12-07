// ============================================================================
// TERRAIN.FX
// 红警3自定义地形着色器：
//   - 高画质 (TerrainTile / Cliff / Road / Scorch)：sm_3_0，相对相机坐标 WorldPE，
//     macroColor 调制漫反射与最低粗糙度，独立阳光/点光源 Fresnel，逐像素战争迷雾（不影响点光源）
//   - 中画质 (*_M)：sm_3_0，精简无常规法线/切线 VS（内置顶点战争迷雾），sRGB 空间，
//     ddx/ddy 面法线漫反射 + macroColor + 三线性 PCF 阴影
//   - 阴影与深度 (_CreateShadowMap / _CreateDepthMap)：sm_2_0
// ============================================================================

// 编译开关：启用官方半截断 Lambert 顶点氛围光（默认关闭）
// #define VERTEX_ACCENT_LIGHT

string DefaultParameterScopeBlock = "material";

int _SasGlobal : SasGlobal
<
    string UIWidget = "None";
    int3 SasVersion = int3(1, 0, 0);
    int MaxLocalLights = 8;
> = 0;

// ============================================================================
// 共享引擎常量与固定寄存器布局（与 RegisterMap.fxh / GlobalParameters.fxh 一致）
// ============================================================================

shared float3 RecolorColorDummy
: register(vs, c0) : register(ps, c0)
<   bool unmanaged = true; > = float3(1.0, 1.0, 1.0);

shared float OpacityOverride
: register(vs, c1) : register(ps, c1)
<   bool unmanaged = true; > = 1.0;

shared float3 TintColor
: register(vs, c2) : register(ps, c2)
<   bool unmanaged = true; > = float3(1.0, 1.0, 1.0);

shared float3 NoCloudMultiplier
: register(vs, c3) : register(ps, c3)
<   bool unmanaged = true; > = float3(1.0, 1.0, 1.0);

shared float3 AmbientLightColor
: register(vs, c4) : register(ps, c4)
<   bool unmanaged = true; > = float3(0.25, 0.25, 0.25);

// C5-C10
shared struct { float3 Color; float3 Direction; }
DirectionalLight[3]
: register(vs, c5) : register(ps, c5)
<   bool unmanaged = true; > = {
    1.0, 1.0, 1.0,   0.0, 0.0, 1.0,
    0.4, 0.5, 0.6,   0.0, 1.0, 0.0,
    0.3, 0.2, 0.1,   1.0, 0.0, 0.0
};

// C89-C112 (2x8+...=24 float4)
shared struct PointLightSetup { float3 Color; float3 Position; float2 Range_Inner_Outer; }
PointLight[8]
: register(c89)
<   bool unmanaged = true; >;

// C113-C116
shared float4x4 ShadowMapWorldToShadow
: register(c113)
<   bool unmanaged = true; >;

// C117-C118
shared struct CloudSetup { float4 WorldPositionMultiplier_XYZZ; float2 CurrentOffsetUV; } Cloud
: register(c117)
<   bool unmanaged = true; >;

// C119-C122
shared float4x4 ViewProjection : ViewProjection
: register(c119)
<   bool unmanaged = true; >;

// C123
shared float3 EyePosition
: register(c123)
<   bool unmanaged = true; >;

// ============================================================================
// SAS 绑定全局参数
// ============================================================================

struct ShroudSetup { float4 ScaleUV_OffsetUV; } Shroud
<   string UIWidget = "None";
    string SasBindAddress = "Terrain.Shroud"; > = { 1.0, 1.0, 0.0, 0.0 };

float4 Shadowmap_Zero_Zero_OneOverMapSize_OneOverMapSize
<   string UIWidget = "None";
    string SasBindAddress = "Sas.Shadow[0].Zero_Zero_OneOverMapSize_OneOverMapSize"; >
    = float4(0.0, 0.0, 1.0 / 1024.0, 1.0 / 1024.0);

int NumPointLights
<   string UIWidget = "None";
    string SasBindAddress = "Sas.NumPointLights"; > = 0;

float Time : Time;

float2 MapCellSize
<   string UIWidget = "None";
    string SasBindAddress = "Terrain.Map.CellSize"; > = float2(10.0, 10.0);

bool HasShadow
<   string UIWidget = "None";
    string SasBindAddress = "Sas.HasShadow"; > = false;

bool IsTerrainAtlasEnabled
<   string UIWidget = "None";
    string SasBindAddress = "Terrain.IsTerrainAtlasEnabled"; > = false;

// ============================================================================
// 纹理与采样器
// ============================================================================

texture MacroSampler
<   string UIWidget = "None";
    string SasBindAddress = "Terrain.MacroTexture"; >;
sampler2D MacroSamplerSampler
<   string Texture = "MacroSampler";
    string UIWidget = "None";
    string SasBindAddress = "Terrain.MacroTexture"; > = sampler_state
{
    Texture   = <MacroSampler>;
    MinFilter = 2;
    MagFilter = 2;
    MipFilter = 2;
    AddressU  = 1;
    AddressV  = 1;
};

texture ShroudSampler
<   string UIWidget = "None";
    string SasBindAddress = "Terrain.Shroud.Texture"; >;
sampler2D ShroudSamplerSampler
<   string Texture = "ShroudSampler";
    string UIWidget = "None";
    string SasBindAddress = "Terrain.Shroud.Texture"; > = sampler_state
{
    Texture   = <ShroudSampler>;
    MinFilter = 2;
    MagFilter = 2;
    MipFilter = 0; // 关闭 Mip，确保中画质 VS tex2Dlod 兼容
    AddressU  = 3;
    AddressV  = 3;
};

texture CloudSampler
<   string UIWidget = "None";
    string SasBindAddress = "Terrain.Cloud.Texture"; >;
sampler2D CloudSamplerSampler
<   string Texture = "CloudSampler";
    string UIWidget = "None";
    string SasBindAddress = "Terrain.Cloud.Texture"; > = sampler_state
{
    Texture   = <CloudSampler>;
    MinFilter = 2;
    MagFilter = 2;
    MipFilter = 1;
    AddressU  = 1;
    AddressV  = 1;
};

texture ShadowMap
<   string UIWidget = "None";
    string SasBindAddress = "Sas.Shadow[0].ShadowMap"; >;
sampler2D ShadowMapSampler
<   string Texture = "ShadowMap";
    string UIWidget = "None";
    string SasBindAddress = "Sas.Shadow[0].ShadowMap"; > = sampler_state
{
    Texture   = <ShadowMap>;
    MinFilter = 1;
    MagFilter = 1;
    MipFilter = 0;
    AddressU  = 3;
    AddressV  = 3;
};

texture BaseSamplerClamped
<   string UIWidget = "None";
    string SasBindAddress = "Terrain.BaseTexture";
    int WW3DDynamicSet = 2; >;
sampler2D BaseSamplerClampedSampler
<   string Texture = "BaseSamplerClamped";
    string UIWidget = "None";
    string SasBindAddress = "Terrain.BaseTexture";
    int WW3DDynamicSet = 2; > = sampler_state
{
    Texture       = <BaseSamplerClamped>;
    MinFilter     = 3;
    MagFilter     = 2;
    MipFilter     = 2;
    MaxAnisotropy = 4;
    AddressU      = 3;
    AddressV      = 3;
};

texture BaseSamplerWrapped
<   string UIWidget = "None";
    string SasBindAddress = "Terrain.BaseTexture";
    int WW3DDynamicSet = 2; >;
sampler2D BaseSamplerWrappedSampler
<   string Texture = "BaseSamplerWrapped";
    string UIWidget = "None";
    string SasBindAddress = "Terrain.BaseTexture";
    int WW3DDynamicSet = 2; > = sampler_state
{
    Texture       = <BaseSamplerWrapped>;
    MinFilter     = 3;
    MagFilter     = 2;
    MipFilter     = 2;
    MaxAnisotropy = 4;
    AddressU      = 1;
    AddressV      = 1;
};

texture NormalSamplerClamped
<   string UIWidget = "None";
    string SasBindAddress = "Terrain.NormalTexture";
    int WW3DDynamicSet = 2; >;
sampler2D NormalSamplerClampedSampler
<   string Texture = "NormalSamplerClamped";
    string UIWidget = "None";
    string SasBindAddress = "Terrain.NormalTexture";
    int WW3DDynamicSet = 2; > = sampler_state
{
    Texture       = <NormalSamplerClamped>;
    MinFilter     = 2;
    MagFilter     = 2;
    MipFilter     = 2;
    MaxAnisotropy = 4;
    AddressU      = 3;
    AddressV      = 3;
};

texture NormalSamplerWrapped
<   string UIWidget = "None";
    string SasBindAddress = "Terrain.NormalTexture";
    int WW3DDynamicSet = 2; >;
sampler2D NormalSamplerWrappedSampler
<   string Texture = "NormalSamplerWrapped";
    string UIWidget = "None";
    string SasBindAddress = "Terrain.NormalTexture";
    int WW3DDynamicSet = 2; > = sampler_state
{
    Texture       = <NormalSamplerWrapped>;
    MinFilter     = 2;
    MagFilter     = 2;
    MipFilter     = 2;
    MaxAnisotropy = 4;
    AddressU      = 1;
    AddressV      = 1;
};

// ============================================================================
// 地形网格解包查找表与渲染模式常量
// ============================================================================

//  The Blendweight is the alpha value at the corner
//
//  0----3
//  |    |
//  |    |
//  1----2

// Since the values is normalize to be > 0, we need to add 1 so -1 become 0 in the lookup table
static const float4 BLENDWEIGHT_LUT[2][13] =
{
    // Normal
    {
        {  1,  1,  1,  1 }, // BLENDTYPE_NONE
        {  1,  1,  2,  2 }, // BLENDTYPE_HORIZONTAL,
        {  2,  2,  1,  1 }, // BLENDTYPE_HORIZONTAL_INVERTED,
        {  2,  1,  1,  2 }, // BLENDTYPE_VERTICAL,
        {  1,  2,  2,  1 }, // BLENDTYPE_VERTICAL_INVERTED,
        {  1,  0,  1,  2 }, // BLENDTYPE_RIGHTDIAGONAL,
        {  0,  1,  2,  1 }, // BLENDTYPE_RIGHTDIAGONAL_INVERTED,
        {  2,  1,  2,  3 }, // BLENDTYPE_RIGHTDIAGONAL_LONG,
        {  1,  2,  3,  2 }, // BLENDTYPE_RIGHTDIAGONAL_LONG_INVERTED,
        {  2,  1,  0,  1 }, // BLENDTYPE_LEFTDIAGONAL,
        {  1,  2,  1,  0 }, // BLENDTYPE_LEFTDIAGONAL_INVERTED,
        {  3,  2,  1,  2 }, // BLENDTYPE_LEFTDIAGONAL_LONG,
        {  2,  3,  2,  1 }, // BLENDTYPE_LEFTDIAGONAL_LONG_INVERTED,
    },
    // Flipped (first column from Normal is moved to the last)
    {
        {  1,  1,  1,  1 }, // BLENDTYPE_NONE
        {  1,  2,  2,  1 }, // BLENDTYPE_HORIZONTAL,
        {  2,  1,  1,  2 }, // BLENDTYPE_HORIZONTAL_INVERTED,
        {  1,  1,  2,  2 }, // BLENDTYPE_VERTICAL,
        {  2,  2,  1,  1 }, // BLENDTYPE_VERTICAL_INVERTED,
        {  0,  1,  2,  1 }, // BLENDTYPE_RIGHTDIAGONAL,
        {  1,  2,  1,  0 }, // BLENDTYPE_RIGHTDIAGONAL_INVERTED,
        {  1,  2,  3,  2 }, // BLENDTYPE_RIGHTDIAGONAL_LONG,
        {  2,  3,  2,  1 }, // BLENDTYPE_RIGHTDIAGONAL_LONG_INVERTED,
        {  1,  0,  1,  2 }, // BLENDTYPE_LEFTDIAGONAL,
        {  2,  1,  0,  1 }, // BLENDTYPE_LEFTDIAGONAL_INVERTED,
        {  2,  1,  2,  3 }, // BLENDTYPE_LEFTDIAGONAL_LONG,
        {  3,  2,  1,  2 }, // BLENDTYPE_LEFTDIAGONAL_LONG_INVERTED,
    }
};

static const float UVOSPC = 469; // UV_OFFSET_PER_CELL
static const float4 TERRAIN_CORNER_INDEX_OFFSET_LUT[2][4] =
{
    // float4(x, y, UV offset x (per cell), UV offset y (per cell) )
    // Normal
    {
        float4( 1, 0,      0,      0 ),
        float4( 0, 0,      0, UVOSPC ),
        float4( 0, 1, UVOSPC, UVOSPC ),
        float4( 1, 1, UVOSPC,      0 ),
    },
    // Flipped
    {
        float4( 0, 0,      0,       0 ),
        float4( 0, 1, UVOSPC,       0 ),
        float4( 1, 1, UVOSPC, -UVOSPC ),
        float4( 1, 0,      0, -UVOSPC ),
    }
};

static const int RenderingMode_TerrainTile = 0;
static const int RenderingMode_Cliff       = 1;
static const int RenderingMode_Road        = 2;
static const int RenderingMode_Scorch      = 3;
static const int RenderingMode_NumOf       = 4;

// ============================================================================
// 高画质顶点着色器 (sm_3_0)
// ============================================================================

struct VSOutputDefault
{
    float4 Position                      : POSITION;
    float4 Color_Accent_Blend            : COLOR0;    // RGB: 氛围光/2 (启用 VERTEX_ACCENT_LIGHT 时); A: 顶点 Alpha
    float4 BaseTexCoord_BlendWeight      : TEXCOORD0;
    float4 BlendTex1Coord_BlendTex2Coord : TEXCOORD1;
    float4 ShroudCloudUV                 : TEXCOORD2; // XY: 战争迷雾 UV; ZW: 云贴图 UV
    float4 ShadowMapClipSpace            : TEXCOORD3;
    float3 WorldPE                       : TEXCOORD4; // 世界空间位置相对相机向量 (Position - EyePosition)
    float3 WorldN                        : TEXCOORD5;
    float3 WorldT                        : TEXCOORD6;
    float3 WorldB                        : TEXCOORD7;
};

VSOutputDefault VS_Default(
    float3 Position : POSITION,
    float3 Normal   : NORMAL,
    float4 Color    : COLOR0,
    float2 BaseTexCoord : TEXCOORD0,
    float3 Tangent  : TANGENT,
    float3 Binormal : BINORMAL,
    uniform int  renderingMode,
    uniform bool isTextureAtlasEnabled
)
{
    VSOutputDefault o;

    float4 worldPosition = float4(Position.xyz, 1.0);
    o.Position = mul(worldPosition, ViewProjection);
    o.WorldPE  = Position - EyePosition;

    float3 unitNormal = normalize(Normal);
    o.WorldN = unitNormal;

#ifdef VERTEX_ACCENT_LIGHT
    // 官方半截断 Lambert 氛围光（/2 避免 COLOR0 [0,1] 钳制，PS 中 *2 还原）
    float3 accentLight = DirectionalLight[1].Color * saturate(dot(unitNormal, DirectionalLight[1].Direction))
                       + DirectionalLight[2].Color * saturate(dot(unitNormal, DirectionalLight[2].Direction));
    o.Color_Accent_Blend = float4(accentLight * 0.5, Color.w);
#else
    o.Color_Accent_Blend = float4(0.0, 0.0, 0.0, Color.w);
#endif

    if (renderingMode == RenderingMode_Scorch)
    {
        o.WorldT = Tangent;
        o.WorldB = Binormal;
    }
    else
    {
        // 平地水平切线基并按法线 Z 衰减，防止陡坡/竖直面退化（避开官方 BUG-10）
        float flatTangentScale = saturate(unitNormal.z);
        o.WorldT = float3(0.0, -flatTangentScale, 0.0);
        o.WorldB = float3(-flatTangentScale, 0.0, 0.0);
    }

    o.BaseTexCoord_BlendWeight      = float4(BaseTexCoord, 0.0, 0.0);
    o.BlendTex1Coord_BlendTex2Coord = float4(0.0, 0.0, 0.0, 0.0);

    // 内联计算战争迷雾与云影 UV
    o.ShroudCloudUV.xy = (worldPosition.xy + Shroud.ScaleUV_OffsetUV.zw) * Shroud.ScaleUV_OffsetUV.xy;
    float4 multipliedCloudUV = worldPosition.xyzz * Cloud.WorldPositionMultiplier_XYZZ;
    o.ShroudCloudUV.zw = multipliedCloudUV.xy - multipliedCloudUV.zw + Cloud.CurrentOffsetUV;

    o.ShadowMapClipSpace = mul(worldPosition, ShadowMapWorldToShadow);
    return o;
}

VSOutputDefault VS_TerrainTile(
    float4 Position_BlendWeight1 : POSITION,
    float4 Normal_BlendWeight2   : NORMAL0,
    float2 BaseTexCoord          : TEXCOORD0,
    float2 BlendTex1Coord        : TEXCOORD1,
    float2 BlendTex2Coord        : TEXCOORD2,
    float3 Tangent               : TANGENT,
    float3 Binormal              : BINORMAL,
    uniform bool isTextureAtlasEnabled
)
{
    VSOutputDefault Out;
    float3 Position     = Position_BlendWeight1.xyz;
    float3 Normal       = Normal_BlendWeight2.xyz;
    float  BlendWeight1 = 0.0;
    float  BlendWeight2 = 0.0;

    if (isTextureAtlasEnabled)
    {
        Normal         = (Normal_BlendWeight2.xyz / 100.0) - 1.0;
        BaseTexCoord   = (BaseTexCoord   / 30000.0);
        BlendTex1Coord = (BlendTex1Coord / 30000.0);
        BlendTex2Coord = (BlendTex2Coord / 30000.0);
        BlendWeight1   = Position_BlendWeight1.w - 1.0;
        BlendWeight2   = Normal_BlendWeight2.w   - 1.0;
    }

    Out = VS_Default(
        Position,
        Normal,
        float4(1.0, 1.0, 1.0, 1.0),
        BaseTexCoord,
        Tangent,
        Binormal,
        RenderingMode_TerrainTile,
        isTextureAtlasEnabled
    );

    if (isTextureAtlasEnabled)
    {
        // Note: intentionally switch 1 and 2
        Out.BaseTexCoord_BlendWeight.z       = BlendWeight2;
        Out.BaseTexCoord_BlendWeight.w       = BlendWeight1;
        Out.BlendTex1Coord_BlendTex2Coord.xy = BlendTex1Coord.xy;
        Out.BlendTex1Coord_BlendTex2Coord.zw = BlendTex2Coord.yx;
    }

    return Out;
}

VSOutputDefault VS_TerrainScorch(
    float4 Position_BlendWeight1 : POSITION,
    float4 Normal_unpack         : NORMAL0,
    float4 Color                 : COLOR0,
    float2 BaseTexCoord          : TEXCOORD0,
    float4 Tangent_unpack        : TANGENT,
    float4 Binormal_unpack       : BINORMAL
)
{
    float3 Position = Position_BlendWeight1.xyz;
    float3 Normal   = (Normal_unpack.xyz   * 255.0 / 100.0) - 1.0;
    float3 Tangent  = (Tangent_unpack.xyz  * 255.0 / 100.0) - 1.0;
    float3 Binormal = (Binormal_unpack.xyz * 255.0 / 100.0) - 1.0; // 修复官方 BUG-01：使用 Binormal_unpack

    BaseTexCoord = (BaseTexCoord / 30000.0);

    return VS_Default(
        Position,
        Normal,
        Color,
        BaseTexCoord,
        Tangent,
        Binormal,
        RenderingMode_Scorch,
        false
    );
}

// ============================================================================
// 高画质像素着色器 (ps_3_0)
// ============================================================================

float4 PS_Default(
    VSOutputDefault i,
    uniform int       renderingMode,
    uniform sampler2D baseSampler,
    uniform sampler2D normalSampler,
    uniform bool      isTextureAtlasEnabled
) : COLOR
{
    // 风格化光照常数
    const float MinRoughness_Dark   = 0.40;
    const float MinRoughness_Bright = 0.10;
    const float BumpScale           = 1.333;
    const float K_diffuse           = 1.0;
    const float K_specular          = 1.0;
    const float K_ambient           = 0.5;
    const float K_envSpec           = 1.0;
    const float K_pointLight        = 1.0;

    float3 WorldP = i.WorldPE + EyePosition;

    float2 BaseTexCoord     = i.BaseTexCoord_BlendWeight.xy;
    float4 baseTextureValue = tex2D(baseSampler, BaseTexCoord);

    float2 macroUV    = WorldP.xy / (MapCellSize.xy * 64.0);
    float3 macroColor = tex2D(MacroSamplerSampler, macroUV).rgb;

    // Doing first and second blend
    float2 blendWeight = saturate(i.BaseTexCoord_BlendWeight.wz);

    if (renderingMode == RenderingMode_TerrainTile && isTextureAtlasEnabled)
    {
        float4 texColor1 = tex2D(baseSampler, i.BlendTex1Coord_BlendTex2Coord.xy);
        float4 texColor2 = tex2D(baseSampler, i.BlendTex1Coord_BlendTex2Coord.wz);
        baseTextureValue = lerp(baseTextureValue, texColor1, blendWeight.x);
        baseTextureValue = lerp(baseTextureValue, texColor2, blendWeight.y);
    }

    float3 baseColor = baseTextureValue.xyz * macroColor;
    baseColor *= baseColor; // GAMMA

    float opacity = i.Color_Accent_Blend.w;

    if (renderingMode == RenderingMode_Road || renderingMode == RenderingMode_Scorch)
    {
        opacity *= baseTextureValue.w;
    }

    // Add normal mapping
    float2 normalmap = 0;
    float  specmap   = 0;

    if (renderingMode == RenderingMode_Road || renderingMode == RenderingMode_Scorch)
    {
        float4 normal_specular = tex2D(normalSampler, BaseTexCoord);
        normalmap = normal_specular.xy * 2 - 1;

        if (renderingMode != RenderingMode_Scorch)
        {
            specmap = normal_specular.w;
        }
    }
    else
    {
        float4 normal_specular = tex2D(normalSampler, BaseTexCoord);

        // Select specular mask channel by renderingMode so non-atlas TerrainTile reads baseTextureValue.w (BUG-27 fix)
        if ((renderingMode == RenderingMode_TerrainTile) && (isTextureAtlasEnabled))
        {
            float4 normal_specular1 = tex2D(normalSampler, i.BlendTex1Coord_BlendTex2Coord.xy);
            float4 normal_specular2 = tex2D(normalSampler, i.BlendTex1Coord_BlendTex2Coord.wz);
            specmap = baseTextureValue.w;
            normal_specular = lerp(normal_specular, normal_specular1, blendWeight.x);
            normal_specular = lerp(normal_specular, normal_specular2, blendWeight.y);
        }
        else if (renderingMode == RenderingMode_TerrainTile)
        {
            specmap = baseTextureValue.w;
        }
        else
        {
            specmap = normal_specular.z;
        }

        normalmap = normal_specular.xy * 2 - 1;
    }

    //DO NOT CHANGE ABOVE

    // ------------------------------------------------------------------------
    // 1. 世界空间法线、视线与反射向量
    // ------------------------------------------------------------------------
    float3 N = normalize(i.WorldN + (normalmap.x * i.WorldB + normalmap.y * i.WorldT) * BumpScale);
    float3 V = normalize(-i.WorldPE);
    float3 R = reflect(-V, N);

    // ------------------------------------------------------------------------
    // 2. 风格化粗糙度（由 macroColor 扰动最低粗糙度）与高光参数
    // ------------------------------------------------------------------------
    float  macroLuma           = dot(macroColor, float3(0.333333, 0.333333, 0.333333));
    float  minRoughness        = lerp(MinRoughness_Dark, MinRoughness_Bright, macroLuma);
    float  perceptualRoughness = lerp(1.0, minRoughness, specmap);
    float  linearRoughness     = perceptualRoughness * perceptualRoughness;
    float  specOOA             = 1.0 / linearRoughness; // specmap=0 时等于 1.0，实现严格 90 度截断

    float  specPeak    = (specmap * specmap) * K_specular; // 峰值 = specmap^2，不受粗糙度影响
    float  directF0    = specmap;                          // 无色调，直射光 F0 = specmap
    float3 diffuseTerm = baseColor * K_diffuse;

    // ------------------------------------------------------------------------
    // 3. 环境光漫反射（无 AO）+ 环境光镜面反射（仅受 AmbientLightColor，F0=0）
    // ------------------------------------------------------------------------
#ifdef VERTEX_ACCENT_LIGHT
    float3 irradi_color = (i.Color_Accent_Blend.rgb * 2.0 + AmbientLightColor) * K_ambient;
#else
    float3 irradi_color = AmbientLightColor * K_ambient;
#endif

    float omNV       = 1.0 - saturate(dot(V, N));
    float omNV2      = omNV * omNV;
    float envFresnel = omNV2 * omNV2; // saturate(dotVN) 四次方掠射增量

    float3 ambientALL = irradi_color * baseColor
                      + AmbientLightColor * ((specmap * specmap) * envFresnel * K_envSpec);

    // ------------------------------------------------------------------------
    // 4. 阳光直射光：内联三线性 PCF 阴影 + 云影 + dot(V, Lsun) Fresnel + 抛物线高光
    // ------------------------------------------------------------------------
    float3 sunDir   = DirectionalLight[0].Direction;
    float3 sunColor = DirectionalLight[0].Color;
    float  sunTilt  = dot(N, sunDir);
    float  sunMask  = (sunTilt > 0.0) ? 1.0 : 0.0;

    if (HasShadow)
    {
        float3 ShadowMapUV  = i.ShadowMapClipSpace.xyz / i.ShadowMapClipSpace.w;
        float4 SM4          = Shadowmap_Zero_Zero_OneOverMapSize_OneOverMapSize;
        float2 fractionalUV = frac(ShadowMapUV.xy / SM4.w);

        float4 samples;
        samples.x = tex2Dlod(ShadowMapSampler, float4(ShadowMapUV.xy,          0.0, 0.0)).x;
        samples.y = tex2Dlod(ShadowMapSampler, float4(ShadowMapUV.xy + SM4.yz, 0.0, 0.0)).x;
        samples.z = tex2Dlod(ShadowMapSampler, float4(ShadowMapUV.xy + SM4.zx, 0.0, 0.0)).x;
        samples.w = tex2Dlod(ShadowMapSampler, float4(ShadowMapUV.xy + SM4.zw, 0.0, 0.0)).x;

        float4 sunlightquad = saturate((samples - ShadowMapUV.z) * 255.0 + 0.25);
        float2 bLR = lerp(sunlightquad.xy, sunlightquad.zw, fractionalUV.x);
        float  bUD = lerp(bLR.x, bLR.y, fractionalUV.y);
        sunColor *= bUD;
    }

    float3 cloudColor = tex2D(CloudSamplerSampler, i.ShroudCloudUV.zw).rgb;
    sunColor *= cloudColor * cloudColor;

    float sin2Theta_sun = 0.5 - 0.5 * dot(V, sunDir);
    float f_sun         = sin2Theta_sun * sin2Theta_sun;
    float fresnel_sun   = lerp(directF0, 1.0, f_sun);

    float sunLobe = saturate(dot(R, sunDir) * specOOA - specOOA + 1.0);
    float sunSpec = (sunLobe * sunLobe) * specPeak * fresnel_sun;

    float3 sunALL = (diffuseTerm * saturate(sunTilt) + sunSpec) * (sunColor * sunMask);

    // ------------------------------------------------------------------------
    // 5. 点光源循环：半径空间归一化 + 独立基于 dot(V, PLL) 的 Fresnel
    // ------------------------------------------------------------------------
    float3 PLdiffLight = 0.0;
    float3 PLspecLight = 0.0;

    for (int itpl = 0; itpl < min(8, NumPointLights); itpl++)
    {
        float3 PLpos      = PointLight[itpl].Position - WorldP;
        float3 PLcolor    = PointLight[itpl].Color;
        float  PLrangeMAX = PointLight[itpl].Range_Inner_Outer.y;

        if (PLrangeMAX < 1.0) { continue; }
        float3 PLrelative = PLpos / PLrangeMAX;
        float  PLdist     = length(PLrelative);
        if (PLdist > 1.0) { continue; }

        float3 PLL    = PLrelative / PLdist;
        float  PLtilt = dot(PLL, N);
        if (PLtilt <= 0.0) { continue; }

        float sin2Theta_pl = 0.5 - 0.5 * dot(V, PLL);
        float f_pl         = sin2Theta_pl * sin2Theta_pl;
        float fresnel_pl   = lerp(directF0, 1.0, f_pl);

        float  plLobe  = saturate(dot(R, PLL) * specOOA - specOOA + 1.0);
        float  plRem   = 1.0 - PLdist;
        float  decay   = (plRem * plRem) * (plRem * (1.0 + 3.0 * PLdist));
        float3 plAtten = PLcolor * decay;

        PLdiffLight += plAtten * PLtilt;
        PLspecLight += plAtten * ((plLobe * plLobe) * fresnel_pl);
    }

    float3 PLtotal = (PLdiffLight * diffuseTerm + PLspecLight * specPeak) * K_pointLight;

    // ------------------------------------------------------------------------
    // 6. 战争迷雾（仅遮蔽环境光与阳光，不影响点光源）与输出
    // ------------------------------------------------------------------------
    float3 shroudColor = tex2D(ShroudSamplerSampler, i.ShroudCloudUV.xy).rgb;
    float3 OUTCOLOR    = (ambientALL + sunALL) * shroudColor + PLtotal;

    if (renderingMode == RenderingMode_TerrainTile)
    {
        opacity = 1.0;
    }

    OUTCOLOR = clamp(OUTCOLOR, 0.0, 64.0);
    return float4(OUTCOLOR, opacity);
}

// ============================================================================
// 高画质 Techniques (vs_3_0 / ps_3_0)
// ============================================================================

VertexShader VS_TerrainTile_Array[2] =
{
    compile vs_3_0 VS_TerrainTile(false),
    compile vs_3_0 VS_TerrainTile(true)
};

PixelShader PS_TerrainTile_Array[2] =
{
    compile ps_3_0 PS_Default(RenderingMode_TerrainTile, BaseSamplerClampedSampler, NormalSamplerClampedSampler, false),
    compile ps_3_0 PS_Default(RenderingMode_TerrainTile, BaseSamplerClampedSampler, NormalSamplerClampedSampler, true)
};

technique TerrainTile
{
    pass P0
    {
        VertexShader     = (VS_TerrainTile_Array[IsTerrainAtlasEnabled]);
        PixelShader      = (PS_TerrainTile_Array[IsTerrainAtlasEnabled]);
        ZEnable          = true;
        ZWriteEnable     = true;
        ZFunc            = 4;
        CullMode         = 2;
        AlphaTestEnable  = false;
        AlphaBlendEnable = false;
    }
}

technique Cliff
{
    pass P0
    {
        VertexShader     = compile vs_3_0 VS_Default(RenderingMode_Cliff, false);
        PixelShader      = compile ps_3_0 PS_Default(RenderingMode_Cliff, BaseSamplerWrappedSampler, NormalSamplerWrappedSampler, false);
        ZEnable          = true;
        ZWriteEnable     = false;
        ZFunc            = 4;
        CullMode         = 2;
        AlphaTestEnable  = false;
        AlphaBlendEnable = true;
        SrcBlend         = 5;
        DestBlend        = 6;
    }
}

technique Road
{
    pass P0
    {
        VertexShader     = compile vs_3_0 VS_Default(RenderingMode_Road, false);
        PixelShader      = compile ps_3_0 PS_Default(RenderingMode_Road, BaseSamplerWrappedSampler, NormalSamplerWrappedSampler, false);
        ZEnable          = true;
        ZWriteEnable     = false;
        ZFunc            = 4;
        CullMode         = 2;
        AlphaTestEnable  = false;
        AlphaBlendEnable = true;
        SrcBlend         = 5;
        DestBlend        = 6;
        DepthBias        = (-32.0 / 65536.0f);
    }
}

technique Scorch
{
    pass P0
    {
        VertexShader     = compile vs_3_0 VS_TerrainScorch();
        PixelShader      = compile ps_3_0 PS_Default(RenderingMode_Scorch, BaseSamplerClampedSampler, NormalSamplerClampedSampler, false);
        ZEnable          = true;
        ZWriteEnable     = false;
        ZFunc            = 4;
        CullMode         = 2;
        AlphaTestEnable  = false;
        AlphaBlendEnable = true;
        SrcBlend         = 5;
        DestBlend        = 6;
        DepthBias        = (-16.0 / 65536.0f);
    }
}

// ============================================================================
// 中画质精简管线 (*_M，vs_3_0 / ps_3_0)：
//   - 独立 VS（无常规法线/切线/氛围光/云影计算），内置顶点战争迷雾采样
//   - sRGB 空间，ddx/ddy 面法线 Lambert 漫反射 + macroColor + 内联三线性 PCF 阴影
// ============================================================================

struct VSOutput_M
{
    float4 Position                      : POSITION;
    float4 VertexColor                   : COLOR0;    // RGB: Color.rgb * shroudColor; A: 顶点 Alpha
    float4 BaseTexCoord_BlendWeight      : TEXCOORD0;
    float4 BlendTex1Coord_BlendTex2Coord : TEXCOORD1;
    float4 ShadowMapClipSpace            : TEXCOORD2;
    float3 WorldPE                       : TEXCOORD3;
};

VSOutput_M VS_Default_M(
    float3 Position     : POSITION,
    float4 Color        : COLOR0,
    float2 BaseTexCoord : TEXCOORD0
)
{
    VSOutput_M o;

    float4 worldPosition = float4(Position.xyz, 1.0);
    o.Position = mul(worldPosition, ViewProjection);
    o.WorldPE  = Position - EyePosition;

    float2 shroudUV    = (worldPosition.xy + Shroud.ScaleUV_OffsetUV.zw) * Shroud.ScaleUV_OffsetUV.xy;
    float3 shroudColor = tex2Dlod(ShroudSamplerSampler, float4(shroudUV, 0.0, 0.0)).rgb;
    o.VertexColor      = float4(Color.rgb * shroudColor, Color.w);

    o.BaseTexCoord_BlendWeight      = float4(BaseTexCoord, 0.0, 0.0);
    o.BlendTex1Coord_BlendTex2Coord = float4(0.0, 0.0, 0.0, 0.0);
    o.ShadowMapClipSpace            = mul(worldPosition, ShadowMapWorldToShadow);

    return o;
}

VSOutput_M VS_TerrainTile_M(
    float4 Position_BlendWeight1 : POSITION,
    float4 Normal_BlendWeight2   : NORMAL0,    // 仅读取 .w 解包 BlendWeight2，跳过法线计算
    float2 BaseTexCoord          : TEXCOORD0,
    float2 BlendTex1Coord        : TEXCOORD1,
    float2 BlendTex2Coord        : TEXCOORD2,
    uniform bool isTextureAtlasEnabled
)
{
    VSOutput_M Out;
    float3 Position     = Position_BlendWeight1.xyz;
    float  BlendWeight1 = 0.0;
    float  BlendWeight2 = 0.0;

    if (isTextureAtlasEnabled)
    {
        BaseTexCoord   = (BaseTexCoord   / 30000.0);
        BlendTex1Coord = (BlendTex1Coord / 30000.0);
        BlendTex2Coord = (BlendTex2Coord / 30000.0);
        BlendWeight1   = Position_BlendWeight1.w - 1.0;
        BlendWeight2   = Normal_BlendWeight2.w   - 1.0;
    }

    Out = VS_Default_M(Position, float4(1.0, 1.0, 1.0, 1.0), BaseTexCoord);

    if (isTextureAtlasEnabled)
    {
        Out.BaseTexCoord_BlendWeight.z       = BlendWeight2;
        Out.BaseTexCoord_BlendWeight.w       = BlendWeight1;
        Out.BlendTex1Coord_BlendTex2Coord.xy = BlendTex1Coord.xy;
        Out.BlendTex1Coord_BlendTex2Coord.zw = BlendTex2Coord.yx;
    }

    return Out;
}

VSOutput_M VS_TerrainScorch_M(
    float4 Position_BlendWeight1 : POSITION,
    float4 Color                 : COLOR0,
    float2 BaseTexCoord          : TEXCOORD0
)
{
    float3 Position = Position_BlendWeight1.xyz;
    BaseTexCoord = (BaseTexCoord / 30000.0);

    return VS_Default_M(Position, Color, BaseTexCoord);
}

float4 PS_Default_M(
    VSOutput_M i,
    uniform int       renderingMode,
    uniform sampler2D baseSampler,
    uniform bool      isTextureAtlasEnabled
) : COLOR
{
    float2 BaseTexCoord     = i.BaseTexCoord_BlendWeight.xy;
    float4 baseTextureValue = tex2D(baseSampler, BaseTexCoord);

    if (renderingMode == RenderingMode_TerrainTile && isTextureAtlasEnabled)
    {
        float2 blendWeight = saturate(i.BaseTexCoord_BlendWeight.wz);
        float4 texColor1   = tex2D(baseSampler, i.BlendTex1Coord_BlendTex2Coord.xy);
        float4 texColor2   = tex2D(baseSampler, i.BlendTex1Coord_BlendTex2Coord.wz);
        baseTextureValue   = lerp(baseTextureValue, texColor1, blendWeight.x);
        baseTextureValue   = lerp(baseTextureValue, texColor2, blendWeight.y);
    }

    float3 WorldP     = i.WorldPE + EyePosition;
    float2 macroUV    = WorldP.xy / (MapCellSize.xy * 64.0);
    float3 macroColor = tex2D(MacroSamplerSampler, macroUV).rgb;
    float3 baseColor  = baseTextureValue.xyz * macroColor; // 全程 sRGB 空间，不做平方转换

    float opacity = i.VertexColor.a;
    if (renderingMode == RenderingMode_Road || renderingMode == RenderingMode_Scorch)
    {
        opacity *= baseTextureValue.w;
    }
    if (renderingMode == RenderingMode_TerrainTile)
    {
        opacity = 1.0;
    }

    // 通过屏幕空间导数重构几何面法线并朝向相机翻转
    float3 flatN = normalize(cross(ddx(i.WorldPE), ddy(i.WorldPE)));
    flatN        = (dot(flatN, -i.WorldPE) < 0.0) ? -flatN : flatN;

    float3 sunColor   = DirectionalLight[0].Color;
    float  sunLambert = saturate(dot(flatN, DirectionalLight[0].Direction));

    if (HasShadow)
    {
        float3 ShadowMapUV  = i.ShadowMapClipSpace.xyz / i.ShadowMapClipSpace.w;
        float4 SM4          = Shadowmap_Zero_Zero_OneOverMapSize_OneOverMapSize;
        float2 fractionalUV = frac(ShadowMapUV.xy / SM4.w);

        float4 samples;
        samples.x = tex2Dlod(ShadowMapSampler, float4(ShadowMapUV.xy,          0.0, 0.0)).x;
        samples.y = tex2Dlod(ShadowMapSampler, float4(ShadowMapUV.xy + SM4.yz, 0.0, 0.0)).x;
        samples.z = tex2Dlod(ShadowMapSampler, float4(ShadowMapUV.xy + SM4.zx, 0.0, 0.0)).x;
        samples.w = tex2Dlod(ShadowMapSampler, float4(ShadowMapUV.xy + SM4.zw, 0.0, 0.0)).x;

        float4 sunlightquad = saturate((samples - ShadowMapUV.z) * 255.0 + 0.25);
        float2 bLR = lerp(sunlightquad.xy, sunlightquad.zw, fractionalUV.x);
        float  bUD = lerp(bLR.x, bLR.y, fractionalUV.y);
        sunColor *= bUD;
    }

    float3 OUTCOLOR = baseColor * (AmbientLightColor + sunColor * sunLambert) * i.VertexColor.rgb;
    OUTCOLOR = clamp(OUTCOLOR, 0.0, 64.0);
    return float4(OUTCOLOR, opacity);
}

// ============================================================================
// 中画质 Techniques (vs_3_0 / ps_3_0)
// ============================================================================

VertexShader VS_TerrainTile_M_Array[2] =
{
    compile vs_3_0 VS_TerrainTile_M(false),
    compile vs_3_0 VS_TerrainTile_M(true)
};

PixelShader PS_TerrainTile_M_Array[2] =
{
    compile ps_3_0 PS_Default_M(RenderingMode_TerrainTile, BaseSamplerClampedSampler, false),
    compile ps_3_0 PS_Default_M(RenderingMode_TerrainTile, BaseSamplerClampedSampler, true)
};

technique TerrainTile_M
{
    pass P0
    {
        VertexShader     = (VS_TerrainTile_M_Array[IsTerrainAtlasEnabled]);
        PixelShader      = (PS_TerrainTile_M_Array[IsTerrainAtlasEnabled]);
        ZEnable          = true;
        ZWriteEnable     = true;
        ZFunc            = 4;
        CullMode         = 2;
        AlphaTestEnable  = false;
        AlphaBlendEnable = false;
    }
}

technique Cliff_M
{
    pass P0
    {
        VertexShader     = compile vs_3_0 VS_Default_M();
        PixelShader      = compile ps_3_0 PS_Default_M(RenderingMode_Cliff, BaseSamplerWrappedSampler, false);
        ZEnable          = true;
        ZWriteEnable     = false;
        ZFunc            = 4;
        CullMode         = 2;
        AlphaTestEnable  = false;
        AlphaBlendEnable = true;
        SrcBlend         = 5;
        DestBlend        = 6;
    }
}

technique Road_M
{
    pass P0
    {
        VertexShader     = compile vs_3_0 VS_Default_M();
        PixelShader      = compile ps_3_0 PS_Default_M(RenderingMode_Road, BaseSamplerWrappedSampler, false);
        ZEnable          = true;
        ZWriteEnable     = false;
        ZFunc            = 4;
        CullMode         = 2;
        AlphaTestEnable  = false;
        AlphaBlendEnable = true;
        SrcBlend         = 5;
        DestBlend        = 6;
        DepthBias        = (-32.0 / 65536.0f);
    }
}

technique Scorch_M
{
    pass P0
    {
        VertexShader     = compile vs_3_0 VS_TerrainScorch_M();
        PixelShader      = compile ps_3_0 PS_Default_M(RenderingMode_Scorch, BaseSamplerClampedSampler, false);
        ZEnable          = true;
        ZWriteEnable     = false;
        ZFunc            = 4;
        CullMode         = 2;
        AlphaTestEnable  = false;
        AlphaBlendEnable = true;
        SrcBlend         = 5;
        DestBlend        = 6;
        DepthBias        = (-16.0 / 65536.0f);
    }
}

// ============================================================================
// 阴影图与深度图 Techniques (vs_2_0 / ps_2_0)
// ============================================================================

struct VSOutput_CreateShadowMap
{
    float4 Position  : POSITION;
    float4 ClipSpace : TEXCOORD0;
};

VSOutput_CreateShadowMap VS_CreateShadowMap(float4 Position : POSITION)
{
    VSOutput_CreateShadowMap Out;
    Out.Position  = mul(float4(Position.xyz, 1.0), ViewProjection);
    Out.ClipSpace = Out.Position;
    return Out;
}

float4 PS_CreateShadowMap(VSOutput_CreateShadowMap In) : COLOR
{
    return (In.ClipSpace.z / In.ClipSpace.w);
}

technique _CreateShadowMap
{
    pass P0
    {
        VertexShader     = compile vs_2_0 VS_CreateShadowMap();
        PixelShader      = compile ps_2_0 PS_CreateShadowMap();
        ZEnable          = true;
        ZWriteEnable     = true;
        ZFunc            = 4;
        CullMode         = 2;
        AlphaTestEnable  = false;
        AlphaBlendEnable = false;
    }
}

technique _CreateDepthMap
{
    pass P0
    {
        VertexShader     = compile vs_2_0 VS_CreateShadowMap();
        PixelShader      = compile ps_2_0 PS_CreateShadowMap();
        ZEnable          = true;
        ZWriteEnable     = true;
        ZFunc            = 4;
        CullMode         = 2;
        AlphaTestEnable  = false;
        AlphaBlendEnable = false;
    }
}
