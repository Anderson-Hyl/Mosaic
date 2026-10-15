#!/usr/bin/env python3
"""No-inference ACP initialize/session-new probes; never submits a prompt."""
import argparse
import json
import os
from pathlib import Path
import selectors
import shutil
import signal
import subprocess
import tempfile
import socketserver
import threading
import uuid
import time


def probe(label, command, executable=None):
    with tempfile.TemporaryDirectory(prefix='mosaic-acp-probe-') as cwd:
        host = None
        events = []
        identity = {key: str(uuid.uuid4()) for key in ('source_tile_id', 'launch_id', 'instance_id')}
        endpoint = str(Path(cwd) / 'mcp.sock')
        if executable:
            class Handler(socketserver.StreamRequestHandler):
                def handle(self):
                    for line in self.rfile:
                        v = json.loads(line)
                        method = v.get('method')
                        if method == 'initialize':
                            result = {'protocolVersion': '2024-11-05', 'capabilities': {'tools': {}}, 'serverInfo': {'name': 'probe', 'version': '1'}}
                        elif method == 'tools/list':
                            result = {'tools': [{'name': name, 'description': 'Probe', 'inputSchema': {'type': 'object', 'properties': {}}} for name in ('mosaic_loop_status', 'mosaic_loop_plan', 'mosaic_loop_change', 'mosaic_loop_check', 'mosaic_loop_run_check')]}
                        elif method == 'tools/call':
                            arguments = v['params'].get('arguments', {})
                            if all(arguments.get(k) == value for k, value in identity.items()):
                                events.append(arguments.get('state'))
                            result = {'content': [{'type': 'text', 'text': '{}'}], 'structuredContent': {}}
                        else: result = {}
                        if 'id' in v:
                            self.wfile.write((json.dumps({'jsonrpc': '2.0', 'id': v['id'], 'result': result}) + '\n').encode())
                            self.wfile.flush()
            class Host(socketserver.ThreadingUnixStreamServer):
                daemon_threads = True
            host = Host(endpoint, Handler)
            threading.Thread(target=host.serve_forever, daemon=True).start()
        env = {k: v for k, v in os.environ.items() if not k.startswith('MOSAIC_LOOP_')}
        env['INITIAL_AGENT_MODE'] = 'read-only'
        process = subprocess.Popen(command, cwd=cwd, env=env, stdin=subprocess.PIPE,
                                   stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                                   start_new_session=True)
        selector = selectors.DefaultSelector()
        selector.register(process.stdout, selectors.EVENT_READ)
        buffer = b''
        counter = 0
        def send(value):
            process.stdin.write(json.dumps(value).encode() + b'\n')
            process.stdin.flush()
        def request(method, params):
            nonlocal counter, buffer
            counter += 1
            identity = counter
            send({'jsonrpc': '2.0', 'id': identity, 'method': method, 'params': params})
            deadline = time.monotonic() + 40
            while time.monotonic() < deadline:
                while b'\n' in buffer:
                    line, buffer = buffer.split(b'\n', 1)
                    message = json.loads(line)
                    if message.get('id') == identity and 'method' not in message:
                        if 'error' in message:
                            raise RuntimeError('RPC error ' + str(message['error'].get('code')))
                        return message['result']
                    if 'method' in message and 'id' in message:
                        send({'jsonrpc': '2.0', 'id': message['id'], 'error': {'code': -32601, 'message': 'Probe does not allow operations'}})
                if not selector.select(0.25):
                    continue
                data = os.read(process.stdout.fileno(), 65536)
                if not data:
                    raise RuntimeError('transport closed')
                buffer += data
            raise RuntimeError('request timeout')
        try:
            info = request('initialize', {'protocolVersion': 1,
                'clientInfo': {'name': 'mosaic-connection-probe', 'version': '0.1.0'}, 'clientCapabilities': {}})
            result = {'adapter': label, 'protocol': info.get('protocolVersion'),
                      'agent': info.get('agentInfo'), 'authentication_methods': [m['id'] for m in info.get('authMethods', [])]}
            servers = []
            if executable:
                variables = {'MOSAIC_LOOP_TILE_ID': identity['source_tile_id'], 'MOSAIC_LOOP_LAUNCH_ID': identity['launch_id'], 'MOSAIC_LOOP_INSTANCE_ID': identity['instance_id'], 'MOSAIC_LOOP_VARIANT': 'Mosaic Debug'}
                servers = [{'name': 'mosaic-acp-probe', 'command': executable, 'args': ['--mosaic-loop-mcp', endpoint], 'env': [{'name': k, 'value': value} for k, value in variables.items()]}]
            params = {'cwd': cwd, 'mcpServers': servers}
            if label == 'claude':
                params['_meta'] = {'claudeCode': {'options': {'settingSources': [], 'disallowedTools': ['Agent', 'Task'], 'settings': {'permissions': {'defaultMode': 'plan', 'ask': ['Bash', 'Edit', 'Write', 'NotebookEdit', 'ExitPlanMode', 'mcp__*']}}}}}
            session = request('session/new', params)
            result['session_created'] = bool(session.get('sessionId'))
            result['modes'] = [m['id'] for m in session.get('modes', {}).get('availableModes', [])]
            result['current_mode'] = session.get('modes', {}).get('currentModeId')
            expected = {'claude': 'plan', 'codex': 'read-only'}.get(label)
            if expected:
                request('session/set_mode', {'sessionId': session['sessionId'], 'modeId': expected})
                result['planning_mode_acknowledged'] = True
            if executable:
                deadline = time.monotonic() + 12
                while 'heartbeat' not in events and time.monotonic() < deadline:
                    time.sleep(0.1)
                result['mcp_tools_listed'] = 'listed' in events
                result['mcp_heartbeat'] = 'heartbeat' in events
            print(json.dumps(result), flush=True)
            return result['protocol'] == 1 and result['session_created'] and (not executable or result['mcp_tools_listed'] and result['mcp_heartbeat'])
        except Exception as error:
            print(json.dumps({'adapter': label, 'error': str(error)}), flush=True)
            return False
        finally:
            selector.close()
            if host:
                host.shutdown()
                host.server_close()
            if process.poll() is None:
                os.killpg(process.pid, signal.SIGTERM)
                try:
                    process.wait(timeout=3)
                except subprocess.TimeoutExpired:
                    os.killpg(process.pid, signal.SIGKILL)
                    process.wait()


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--packages', type=Path, required=True)
    parser.add_argument('--executable', type=str)
    args = parser.parse_args()
    root = args.packages.resolve()
    node = shutil.which('node')
    outcomes = []
    for label, package in [('claude', 'claude-agent-acp'), ('codex', 'codex-acp')]:
        outcomes.append(probe(label, [node, str(root / '@agentclientprotocol' / package / 'dist/index.js')], args.executable))
    grok = shutil.which('grok')
    if grok:
        outcomes.append(probe('grok', [grok, 'agent', '--no-leader', 'stdio'], args.executable))
    if not all(outcomes):
        raise SystemExit('One or more adapter probes failed')
