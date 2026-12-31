#!/usr/bin/env python3
"""Exercise the fork's compiled production callback listener, on real loopback sockets."""
import ctypes as C, fcntl, os, pathlib, socket, subprocess, tempfile, threading, time, unittest
from urllib.parse import parse_qsl
from urllib.request import build_opener, ProxyHandler
ROOT=pathlib.Path(__file__).resolve().parents[1]
CB=C.CFUNCTYPE(C.c_int,C.c_char_p,C.c_void_p)
class Listener(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp=tempfile.TemporaryDirectory()
        lib=pathlib.Path(cls.tmp.name,'loopback.so')
        subprocess.run(['cc','-O2','-Wall','-Wextra','-Werror','-shared','-fPIC',str(ROOT/'Classes/Providers/MALoopback.c'),'-o',str(lib)],check=True)
        cls.lib=C.CDLL(str(lib));cls.lib.MAListenLocal.argtypes=[C.POINTER(C.c_uint16)]
        cls.lib.MAWaitForYozoraProbe.argtypes=[C.c_int,C.c_uint16,C.c_double,C.c_char_p]
        cls.lib.MAWaitForCallback.argtypes=[C.c_int,C.c_uint16,C.c_double,CB,C.c_void_p]
    @classmethod
    def tearDownClass(cls):cls.tmp.cleanup()
    def setUp(self):
        port=C.c_uint16();fd=self.lib.MAListenLocal(C.byref(port));self.assertGreaterEqual(fd,0);self.listener=socket.socket(fileno=fd);self.port=port.value
        self.assertEqual(('127.0.0.1',self.port),self.listener.getsockname());self.hits=[];self.result=[]
    def run_listener(self,seconds=2):
        def accept(query,_):
            params=dict(parse_qsl(query.decode()))
            self.hits.append(params)
            return params.get('state')=='fixture' and bool(params.get('code') or params.get('error'))
        self.cb=CB(accept)
        self.worker=threading.Thread(target=lambda:self.result.append(self.lib.MAWaitForCallback(self.listener.fileno(),self.port,seconds,self.cb,None)))
        self.worker.start()
    def reply(self,target='/auth/callback?code=test&state=fixture',method='GET',host=None,extra=''):
        data=f'{method} {target} HTTP/1.1\r\nHost: {host or "127.0.0.1:"+str(self.port)}\r\n{extra}\r\n'.encode()
        with socket.create_connection(('127.0.0.1',self.port),2) as s:
            for part in (data[:15],data[15:]):s.sendall(part)
            return s.recv(600).decode().split('\r\n')[0]
    def tearDown(self):
        self.worker.join(3);self.listener.close();self.assertFalse(self.worker.is_alive())
    def test_reject_unrelated_then_one_fragmented_callback(self):
        self.run_listener()
        self.assertIn('400',self.reply(target='/callback?code=test&state=fixture'))
        self.assertIn('400',self.reply(method='POST'))
        self.assertIn('400',self.reply(host='example.invalid'))
        self.assertIn('400',self.reply(extra='Host: evil.example\r\n'))
        self.assertEqual([],self.hits)
        self.assertIn('400',self.reply(target='/auth/callback?code=test&state=wrong'))
        self.assertIn('200',self.reply());self.worker.join();self.assertEqual([1],self.result)
    def test_disconnected_navigation_does_not_abandon_listener(self):
        # A browser can cancel a speculative connection before sending a request.
        self.run_listener()
        self.assertTrue(fcntl.fcntl(self.listener.fileno(),fcntl.F_GETFL)&os.O_NONBLOCK)
        with socket.create_connection(('127.0.0.1',self.port),2):
            pass
        self.assertIn('200',self.reply());self.worker.join();self.assertEqual([1],self.result)
    def test_partial_interrupted_writes_deliver_complete_browser_page(self):
        # Exercise the real server over TCP with deterministic short writes;
        # normal browsers must get the complete Content-Length body.
        root=pathlib.Path(self.tmp.name)
        adapter=root/'writes.c'; obj=root/'short.o'; lib=root/'short.so'
        adapter.write_text('#include <sys/socket.h>\n#include <errno.h>\n'
                           'ssize_t ma_short_send(int d,const void*b,size_t n,int f){'
                           'static int first=1;if(first){first=0;errno=EINTR;return -1;}'
                           'return send(d,b,n>7?7:n,f);}')
        subprocess.run(['cc','-Wall','-Wextra','-Werror','-O2','-fPIC','-Dsend=ma_short_send','-c',
                        str(ROOT/'Classes/Providers/MALoopback.c'),'-o',str(obj)],check=True)
        subprocess.run(['cc','-Wall','-Wextra','-Werror','-shared','-fPIC',str(obj),str(adapter),'-o',str(lib)],check=True)
        self.lib=C.CDLL(str(lib));self.lib.MAWaitForCallback.argtypes=[C.c_int,C.c_uint16,C.c_double,CB,C.c_void_p]
        self.run_listener()
        target=f'http://127.0.0.1:{self.port}/auth/callback?code=test&state=fixture'
        with build_opener(ProxyHandler({})).open(target,timeout=2) as response:
            body=response.read();self.assertEqual(int(response.headers['Content-Length']),len(body))
            self.assertEqual(b'Return to MintAI OAuth.',body)
        self.worker.join();self.assertEqual([1],self.result)
    def test_user_denial_can_finish_without_code(self):
        self.run_listener();self.assertIn('200',self.reply(target='/auth/callback?error=access_denied&state=fixture'));self.worker.join();self.assertEqual([1],self.result)
    probe_state='dummy_abcdefghijklmnopqrstuvwxyz0123456789-'  # synthetic; length 43
    def run_probe(self,seconds=2):
        self.assertEqual(len(self.probe_state),43)
        self.worker=threading.Thread(target=lambda:self.result.append(self.lib.MAWaitForYozoraProbe(self.listener.fileno(),self.port,seconds,self.probe_state.encode())))
        self.worker.start()
    def test_manual_neutral_probe(self):
        self.run_probe()
        target='/mintai/yozora-test?state='+self.probe_state
        for invalid in ('/auth/callback?state='+self.probe_state,target+'extra',target+'&code=dummy','/mintai/yozora-test?state=dummy'):
            self.assertIn('400',self.reply(target=invalid))
        self.assertIn('400',self.reply(target=target,host='example.invalid'))
        self.assertIn('400',self.reply(target=target,method='POST'))
        finish=target.replace('yozora-test','yozora-return')
        self.assertIn('400',self.reply(target=finish))
        self.assertIn('302',self.reply(target=target))
        self.assertIn('400',self.reply(target=finish+'z'))
        self.assertIn('400',self.reply(target=finish,host='example.invalid'))
        self.assertIn('200',self.reply(target=finish));self.worker.join()
        self.assertEqual([1],self.result)
    def test_neutral_path_does_not_complete_real_signin_listener(self):
        self.run_listener()
        self.assertIn('400',self.reply(target='/mintai/yozora-test?state='+self.probe_state));self.assertEqual([],self.hits)
        self.assertIn('200',self.reply())
    def test_browser_follows_real_neutral_redirect(self):
        self.run_probe()
        source=f'http://127.0.0.1:{self.port}/mintai/yozora-test?state={self.probe_state}'
        client=build_opener(ProxyHandler({}))
        with client.open(source,timeout=2) as reply:
            self.assertEqual(200,reply.status)
            self.assertEqual(source.replace('yozora-test','yozora-return'),reply.geturl())
            self.assertTrue(reply.read().startswith(b'PASS: local navigation only.'))
        self.worker.join();self.assertEqual([1],self.result)
    def test_neutral_timeout(self):
        self.run_probe(.05);self.worker.join();self.assertEqual([0],self.result)
    def test_timeout(self):
        self.run_listener(.1);self.worker.join();self.assertEqual([0],self.result)
if __name__=='__main__':unittest.main()
