import sys
from pathlib import Path
import unittest
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from classify_capture import inspect

PKG='com.ast.openmw'
D='OpenMW-Diag';N='OpenMW-Native';F='OpenMW-Perf'
start=(D,'package='+PKG+' debug=true'); env=(D,'OPENMW_GLES_VERSION=2; LIBGL_ES=2; OPENMW_USER_FILE_STORAGE=/not-shared/')
perf=(F,'frames=300 fps=60.0 avg=16.67ms p50=16.0 p95=17.0 p99=20.0 max=22.0 sunRay n=0 avg=0.0ms max=0.0ms')
def run(*rows):
    return inspect((f'12-26 13:15:12.108 {pid[0] if pid else 1024} 2000 I {tag:8s}: {msg}' for tag,msg,*pid in rows),PKG)
class Capture(unittest.TestCase):
    def test_scoped_live(self):
        r=run(start,env,(N,'openmw.log: I OpenGL Renderer: GL4ES fixture'),perf)
        self.assertEqual((r['status'],r['reported_gl'],r['frames_in_windows'],r['visible_gameplay']),('engine_loop_observed',{'renderer':'GL4ES fixture'},300,'not_tested'))
    def test_no_launch(self):self.assertEqual(run(env,perf)['status'],'insufficient_evidence')
    def test_unknown_package(self):self.assertEqual(run((D,'package=unrelated debug=true'),env,perf)['selected_pid'],None)
    def test_wrong_pid(self):self.assertEqual(run(start,env,(*perf,2048))['frames_in_windows'],0)
    def test_no_fps_from_config(self):self.assertEqual(run(start,env,(F,'target=60'))['status'],'insufficient_evidence')
    def test_no_old_run(self):self.assertEqual(run(start,env,perf,start)['status'],'insufficient_evidence')
    def test_fail_overrides(self):self.assertEqual(run(start,env,perf,('libc','Fatal signal 11'))['status'],'failed')
    def test_fbo_warn(self):self.assertTrue(run(start,env,(N,'openmw.log: FBO setup failed, FBO status= 0x8cd6'),perf)['flags'])
    def test_release_bridge_stale(self):
        r=run((D,'package='+PKG+' debug=false'),env,(N,'openmw.log: Failed to create GraphicsContext'),(N,'openmw.log: OpenGL Vendor: old'))
        self.assertEqual((r['reported_gl'],r['status']),({},'insufficient_evidence'))
    def test_context_failure(self):self.assertEqual(run(start,(N,'openmw.log: Failed to create SDL window: cannot initialize'))['status'],'failed')
    def test_env_override(self):self.assertEqual(run(start,(D,'OPENMW_GLES_VERSION=2; LIBGL_ES=1;'),perf)['status'],'failed')
if __name__=='__main__':unittest.main()
