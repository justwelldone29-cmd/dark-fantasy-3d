#!/usr/bin/env python3
"""Draw and read back the port's depth-packing shader on a host EGL pbuffer.

Requires Linux Mesa/EGL/GLESv2 runtime libraries, not Android or game data.
ES header/vertex attribute substitutions are reported (this does NOT run GL4ES).
"""
import argparse
import ctypes as C
import ctypes.util as util
import json
from pathlib import Path
import re
import sys

# GLES types. Bind void and pointer results explicitly on 64-bit hosts.
I, U, P, F, S = C.c_int, C.c_uint, C.c_void_p, C.c_float, C.c_char_p
IP, UP = C.POINTER(I), C.POINTER(U)

def bind(lib, name, result, *args):
    fn = getattr(lib, name)
    fn.restype, fn.argtypes = result, args
    return fn

def require(value, message):
    if not value:
        raise RuntimeError(message)
    return value

def glsl(path, name):
    text = path.read_text(encoding='utf-8')
    pattern = r'constexpr const char\* ' + name + r' = R"glsl\((.*?)\)glsl";'
    found = re.findall(pattern, text, flags=re.S)
    require(len(found) == 1 and found[0].startswith('#version 120\n'), 'shader absent/changed: ' + name)
    return found[0]

class Unavailable(Exception):
    pass

def probe(root, neutral=None):
    shader_source = root / 'source/buildscripts/patches/openmw052/apply-android-opaque-depth.py'
    v = glsl(shader_source, 'sDepthPackVertex').replace('#version 120', '#version 100\nattribute highp vec4 aVertex;').replace('gl_Vertex', 'aVertex')
    frag = glsl(shader_source, 'sDepthPackFragment').replace('#version 120', '#version 100\nprecision highp float;')
    if neutral is not None:
        # Compile the actual independently written pass body with direct ES equivalents
        # of OpenMW's generated wrappers. The OMWFX parser and GL4ES are not invoked.
        text = neutral.read_text(encoding='utf-8')
        fragment = re.fullmatch(r'fragment neutralPass \{(.*)\}\s*technique \{[^{}]*\}\s*', text, flags=re.S)
        require(fragment is not None, 'unexpected neutral OMWFX structure')
        body = fragment[1].replace('omw_In vec2 omw_TexCoord;', 'varying vec2 uv;')
        body = body.replace('omw_GetLastShader(omw_TexCoord)', 'texture2D(sourceColor, uv)').replace('omw_FragColor', 'gl_FragColor')
        frag = '#version 100\nprecision highp float;\nuniform sampler2D sourceColor;\n' + body
    try:
        e = C.CDLL(ctypes_lib('EGL'))
        g = C.CDLL(ctypes_lib('GLESv2'))
    except (OSError, Unavailable) as ex:
        raise Unavailable('EGL/GLESv2 runtime unavailable') from ex
    # Platform and GL implementation are chosen by the caller; no forced software path.
    display = bind(e,'eglGetDisplay',P,P)(None)
    initialize = bind(e,'eglInitialize',U,P,IP,IP)
    if not display or not initialize(display,None,None):
        raise Unavailable('cannot initialize EGL display; try EGL_PLATFORM=surfaceless')
    finish = bind(e,'eglTerminate',U,P)
    attrs = [0x3033,1, 0x3040,4, 0x3024,8, 0x3023,8, 0x3022,8, 0x3021,8, 0x3038]
    config, count = P(), I()
    try:
        require(bind(e,'eglBindAPI',U,U)(0x30a0),'eglBindAPI ES')
        success = bind(e,'eglChooseConfig',U,P,IP,C.POINTER(P),I,IP)(display,(I*len(attrs))(*attrs),C.byref(config),1,C.byref(count))
        if not success or not count.value:
            raise Unavailable('no RGBA8/pbuffer GLES2 EGL config')
        depths = [0., 0.00012345, 0.03671, 0.123456, 0.501953, 0.709123, 0.99992, 1.]
        neutral_pixels = [tuple((i * a + b) % 256 for a, b in ((37,13),(61,5),(107,18),(43,7))) for i in range(len(depths))]
        width = len(depths)
        surface = bind(e,'eglCreatePbufferSurface',P,P,P,IP)(display,config,(I*5)(0x3057,width,0x3056,1,0x3038))
        ctx = bind(e,'eglCreateContext',P,P,P,P,IP)(display,config,None,(I*3)(0x3098,2,0x3038))
        if not surface or not ctx or not bind(e,'eglMakeCurrent',U,P,P,P,P)(display,surface,surface,ctx):
            raise Unavailable('could not make EGL pbuffer current')
        def fn(name, result=None, *args):
            return bind(g,'gl'+name,result,*args)
        def string(key):
            return (fn('GetString',S,U)(key) or b'').decode('utf-8','replace')
        impl = {'vendor': string(0x1f00), 'renderer': string(0x1f01), 'version': string(0x1f02)}
        if 'GL_OES_texture_float' not in string(0x1f03).split() and 'OpenGL ES 3' not in impl['version']:
            raise Unavailable('float source texture unavailable in this host probe')
        def build_stage(kind, source):
            sid = fn('CreateShader',U,U)(kind); src = S(source.encode())
            fn('ShaderSource',None,U,I,C.POINTER(S),IP)(sid,1,C.byref(src),None)
            fn('CompileShader',None,U)(sid); ok=I()
            fn('GetShaderiv',None,U,U,IP)(sid,0x8b81,C.byref(ok))
            if not ok.value:
                msg=C.create_string_buffer(8192); fn('GetShaderInfoLog',None,U,I,IP,P)(sid,len(msg),None,msg)
                raise RuntimeError('shader did not compile: '+msg.value.decode(errors='replace'))
            return sid
        program=fn('CreateProgram',U)()
        for shader in [build_stage(0x8b31,v), build_stage(0x8b30,frag)]:
            fn('AttachShader',None,U,U)(program,shader)
        fn('LinkProgram',None,U)(program); ok=I()
        fn('GetProgramiv',None,U,U,IP)(program,0x8b82,C.byref(ok)); require(ok.value,'shader program link failed')
        fn('UseProgram',None,U)(program)
        tex=U(); fn('GenTextures',None,I,UP)(1,C.byref(tex)); fn('BindTexture',None,U,U)(0xde1,tex)
        for key,val in [(0x2800,0x2600),(0x2801,0x2600),(0x2802,0x812f),(0x2803,0x812f)]:
            fn('TexParameteri',None,U,U,I)(0xde1,key,val)
        rgba = (F*(4*width))(*([k/255 for p in neutral_pixels for k in p] if neutral else [k for d in depths for k in (d,0.,0.,1.)])); error=fn('GetError',U)
        fn('TexImage2D',None,U,I,I,I,I,I,U,U,P)(0xde1,0,0x1908,width,1,0,0x1908,0x1406,rgba)
        require(error()==0,'float RGBA texture creation failed')
        points=(F*6)(-1,-1,3,-1,-1,3); loc=fn('GetAttribLocation',I,U,S)(program,b'aVertex'); require(loc>=0,'vertex attribute')
        fn('EnableVertexAttribArray',None,U)(loc); fn('VertexAttribPointer',None,U,I,U,C.c_ubyte,I,P)(loc,2,0x1406,0,0,points)
        fn('Viewport',None,I,I,I,I)(0,0,width,1); fn('Disable',None,U)(0x0bd0) # GL_DITHER
        fn('ClearColor',None,F,F,F,F)(1.,0.,1.,0.); fn('Clear',None,U)(0x4000)
        fn('DrawArrays',None,U,I,I)(4,0,3)
        out=(C.c_ubyte*(4*width))();fn('ReadPixels',None,I,I,I,I,U,U,P)(0,0,width,1,0x1908,0x1401,out)
        require(error()==0,'GL draw/readback error')
        pixels=[list(out[4*i:4*i+4]) for i in range(width)]
        if neutral:
            require(pixels == [list(p) for p in neutral_pixels], 'neutral pass changed input color/alpha')
            return {'result':'pass','scope':'host EGL pbuffer; adapted OMWFX input/output wrappers; no GL4ES or Android',**impl,'samples':width,'rgba_matches':width,'pixels':pixels}
        # Mirrored decode of base-255 digit packing. The cleared far plane must remain exact white.
        recovered=[min(1.0, sum(p[c] / 255**(c+1) for c in range(3))) for p in pixels]
        err=max(abs(a-b) for a,b in zip(recovered,depths)); require(err<2e-6,'depth error: '+str(err))
        require(pixels[-1]==[255]*4 and all(p[3]==255 for p in pixels),'far-plane / coverage error')
        return {'result':'pass','scope':'host EGL pbuffer; mapped shader header and vertex input; no GL4ES or Android',**impl,'samples':width,'pixels':pixels,'max_abs_error':err}
    finally:
        # Short-lived, one-shot process: unbind and reclaim all owned resources.
        bind(e,'eglMakeCurrent',U,P,P,P,P)(display,None,None,None)
        if locals().get('ctx'): bind(e,'eglDestroyContext',U,P,P)(display,ctx)
        if locals().get('surface'): bind(e,'eglDestroySurface',U,P,P)(display,surface)
        finish(display)

def ctypes_lib(name):
    path = util.find_library(name)
    if not path: raise Unavailable(name)
    return path

if __name__ == '__main__':
    parser=argparse.ArgumentParser(description=__doc__); parser.add_argument('android_source',type=Path); args=parser.parse_args()
    try:
        result=probe(args.android_source)
    except (Unavailable,RuntimeError,OSError) as exc:
        skip=isinstance(exc,Unavailable); print(json.dumps({'result':'skip' if skip else 'fail','detail':str(exc)})); sys.exit(77 if skip else 1)
    print(json.dumps(result,indent=2))
