"""Reproduce the three accepted ASIO scores and reject different wiring."""
import os
import tempfile
from pathlib import Path
from unittest.mock import Mock, patch
import subprocess

from bench_model import prepare_model
from live import score, trial, shutdown

root=Path(__file__).resolve().parent
with tempfile.TemporaryDirectory() as work:
    os.chdir(work)
    for name, channels, messages in [('',8,1362), ('live-filters.txt',12,1446), ('live-mix3.txt',6,1449)]:
        path=Path(work)/str(channels)
        path.mkdir()
        graph=prepare_model({'model':(root/name).read_text() if name else ''},path,not name)
        plan=score(graph)
        assert plan[0]==channels and sum(map(len,plan[3].values()))==messages
        graph['lanes'][0]['destinations'][0]['mute']=True
        try:
            score(graph)
        except ValueError:
            pass
        else:
            raise AssertionError('muted route was accepted')
    with patch('live.sp.Popen') as popen, patch('live.time.sleep'), patch('live.client',side_effect=ValueError):
        proc=popen.return_value
        proc.stdout.readline.return_value=b'READY'
        proc.poll.return_value=None
        proc.returncode=5
        try:
            shutdown(proc,Mock(),False)
        except RuntimeError as err:
            assert 'exit 5' in str(err)
        else:
            raise AssertionError('reset ignored')
        try:
            trial(None,None,plan,64,False,0)
        except ValueError:
            pass
        else:
            raise AssertionError('original failure was lost')
    with patch('live.sync',side_effect=TimeoutError):
        proc=Mock()
        proc.poll.return_value=None
        proc.wait.side_effect=[subprocess.TimeoutExpired('scsynth',4),1]
        try:
            shutdown(proc,Mock(),True)
        except TimeoutError:
            pass
        else:
            raise AssertionError('shutdown error ignored')
        proc.kill.assert_called_once()
        assert proc.wait.call_count==2
