"""The engine of development_start_timing.sh (DEVELOPMENT_BUILDS.md, section 6). Read that script's header first.

python development_start_timing.py COMPILER FOLDER CHANGE LINES -- FLAGS...

Starts `COMPILER FLAGS...` in FOLDER twice (RUNS, default 2) and prints, for each run:
- the seconds to the program's first output line (or to its end when it prints nothing), to the moment its process
  runs, and to the compiler's own end;
- the peak private bytes of the compiler (every process of COMPILER that is not a compile server), of the compile
  server (a process with --compile-server on its command line) and of the program (a process run from FOLDER's
  .spite/build);
- with LINES (lines joined by a newline, or empty), the seconds each typed line took to be answered: the run then has
  --repl-port=<a free port, the same in every run> added, and the lines are sent once the port listens.
CHANGE says what happens before every run after the first: empty (nothing), `touch<TAB>FILE` (FILE's modified time
is set to now, its bytes unchanged) or `edit<TAB>FILE<TAB>OLD<TAB>NEW` (the first OLD in FILE becomes NEW before the
second run, NEW becomes OLD before the third, and so on, so each run restarts after a one-file edit); an edited file
is put back as it was at the end. Every process it stops has FOLDER on its command line or is
one the run started.
Settings in the environment: TIMEOUT (seconds a run may take, default 900), SETTLE (seconds it keeps sampling once the
program has answered, so the server's peak is seen, default 10), RUNS (default 2), MEMORY_LIMIT (MB the run's
processes may hold together before it is stopped; default none). A run also stops when under 3 GB is available.
"""
import os
import socket
import subprocess
import sys
import threading
import time

import psutil

compiler, folder, change, lines_text = sys.argv[1], os.path.abspath(sys.argv[2]), sys.argv[3], sys.argv[4]
change_parts = change.split('\t') if change else []
flags = sys.argv[sys.argv.index('--') + 1:]
typed_lines = [line for line in lines_text.split('\n') if line.strip()]
timeout = float(os.environ.get('TIMEOUT', '900'))
settle = float(os.environ.get('SETTLE', '10'))
runs = int(os.environ.get('RUNS', '2'))
memory_limit = float(os.environ.get('MEMORY_LIMIT', '0')) * 1024 * 1024
compiler_path = os.path.normcase(os.path.abspath(compiler))
build_folder = os.path.normcase(os.path.join(folder, '.spite', 'build'))
folder_key = os.path.normcase(folder).replace('\\', '/')
megabyte = 1024 * 1024


def free_port():
    with socket.socket() as probe:
        probe.bind(('127.0.0.1', 0))
        return probe.getsockname()[1]


def peak_of(process):
    memory = process.memory_info()
    peak = getattr(memory, 'peak_pagefile', None)
    if peak is None:
        peak = getattr(memory, 'private', None) or memory.rss
    return peak


def kind_of(process):
    try:
        executable = os.path.normcase(process.exe() or '')
        line = ' '.join(process.cmdline())
    except psutil.Error:
        return None
    if '--compile-server' in line:
        return 'server'
    if executable.startswith(build_folder):
        return 'program'
    if executable == compiler_path:
        return 'compiler'
    return None


def ours(root):
    found = {}
    try:
        found[root.pid] = root
        for child in root.children(recursive=True):
            found[child.pid] = child
    except psutil.Error:
        pass
    for process in psutil.process_iter(['exe', 'cmdline']):
        try:
            executable = os.path.normcase(process.info['exe'] or '')
            line = ' '.join(process.info['cmdline'] or []).replace('\\', '/').lower()
        except psutil.Error:
            continue
        if executable.startswith(build_folder) or folder_key.lower() in line:
            found[process.pid] = process
    return list(found.values())


# one port for every run: a kept build is kept only for the same flags
repl_port = free_port()
this_and_its_callers = {os.getpid()} | {parent.pid for parent in psutil.Process().parents()}


def stop_all(root):
    for _ in range(3):
        for process in ours(root):
            if process.pid in this_and_its_callers:
                continue
            try:
                process.kill()
            except psutil.Error:
                pass
        time.sleep(1)


def end_the_run(root, run):
    """Ends the program as a person closing it would: the run then ends, and its compile server rests for the next."""
    for process in ours(root):
        if kind_of(process) == 'program':
            try:
                process.kill()
            except psutil.Error:
                pass
    waited = 0
    while run.poll() is None and waited < 15:
        time.sleep(0.2)
        waited += 0.2
    if run.poll() is None:
        try:
            left = [root] + root.children(recursive=True)
        except psutil.Error:
            left = []
        for process in left:
            if kind_of(process) != 'server' and process.pid not in this_and_its_callers:
                try:
                    process.kill()
                except psutil.Error:
                    pass


def listens(port):
    try:
        with socket.create_connection(('127.0.0.1', port), 1):
            return True
    except OSError:
        return False


def typed(port, line):
    started = time.time()
    with socket.create_connection(('127.0.0.1', port)) as connection:
        connection.sendall((line + '\n').encode('utf-8'))
        data = b''
        while not data.endswith(b'\n'):
            chunk = connection.recv(65536)
            if not chunk:
                break
            data += chunk
    answer = data.decode('utf-8', 'replace').strip().replace('\n', ' ')
    return time.time() - started, answer[:200]


def one_run(number):
    run_flags = list(flags)
    port = None
    if typed_lines:
        port = repl_port
        run_flags.append('--repl-port={}'.format(port))
    output_path = os.path.join(folder, '.spite', 'timing_run_{}.out'.format(number))
    errors_path = os.path.join(folder, '.spite', 'timing_run_{}.err'.format(number))
    os.makedirs(os.path.dirname(output_path), exist_ok=True)
    output = open(output_path, 'wb')
    errors = open(errors_path, 'wb')
    started = time.time()
    run = subprocess.Popen([compiler] + run_flags, cwd=folder, stdout=output, stderr=errors, stdin=subprocess.DEVNULL)
    root = psutil.Process(run.pid)
    peaks = {'compiler': 0, 'server': 0, 'program': 0}
    first_line = None
    first_line_text = ''
    program_at = None
    compiler_end = None
    answered_at = None
    line_times = []
    stopped = ''
    low = 0
    while True:
        now = time.time() - started
        program_alive = False
        private_now = 0
        for process in ours(root):
            kind = kind_of(process)
            if kind is None:
                continue
            try:
                peaks[kind] = max(peaks[kind], peak_of(process))
                memory = process.memory_info()
                private_now += getattr(memory, 'private', memory.rss)
            except psutil.Error:
                continue
            if kind == 'program':
                program_alive = True
                if program_at is None:
                    program_at = now
        if compiler_end is None and run.poll() is not None:
            compiler_end = now
        if first_line is None:
            with open(output_path, 'rb') as written:
                text = written.read().decode('utf-8', 'replace')
            if text.strip():
                first_line = now
                first_line_text = text.strip().split('\n')[0].strip()[:120]
            elif compiler_end is not None and not program_alive and (program_at is not None or 'check' in ' '.join(flags)):
                first_line = now
                first_line_text = '(nothing printed: the program or the check ended)'
            elif port is not None and program_alive and listens(port):
                first_line = now
                first_line_text = '(nothing printed: the program listens for typed lines)'
        if first_line is not None and answered_at is None:
            if port is not None and typed_lines and not line_times:
                waited = 0
                while not listens(port) and waited < timeout:
                    time.sleep(0.2)
                    waited += 0.2
                for line in typed_lines:
                    line_times.append((line,) + typed(port, line))
            answered_at = time.time() - started
        if answered_at is not None and time.time() - started >= answered_at + settle:
            break
        if answered_at is not None and compiler_end is not None and not program_alive and 'check' in ' '.join(flags):
            break
        if compiler_end is not None and program_at is None and first_line is None and 'check' not in ' '.join(flags):
            stopped = 'the compiler ended (exit {}) before the program ran'.format(run.returncode)
            break
        if now > timeout:
            stopped = 'stopped after {:.0f} s'.format(timeout)
            break
        available = psutil.virtual_memory().available
        low = low + 1 if available < 3 * 1024 * megabyte else 0
        if low >= 2:
            stopped = 'stopped after {:.0f} s: under 3 GB available'.format(now)
            break
        if memory_limit and private_now > memory_limit:
            stopped = 'stopped after {:.0f} s at {:.1f} GB private, over MEMORY_LIMIT'.format(
                now, private_now / 1024 / megabyte)
            break
        time.sleep(0.1)
    end_the_run(root, run)
    output.close()
    errors.close()
    return root, {
        'first_line': first_line, 'first_line_text': first_line_text, 'program_at': program_at,
        'compiler_end': compiler_end, 'peaks': peaks, 'lines': line_times, 'stopped': stopped,
        'errors_path': errors_path,
    }


def seconds(value):
    if value is None:
        return '-'
    return '{:.1f} s'.format(value)


original = None
root = None
edit = change_parts[1] if change_parts else ''
if change_parts and change_parts[0] == 'edit':
    with open(edit, 'rb') as edited:
        original = edited.read()
    old_text, new_text = change_parts[2].encode('utf-8'), change_parts[3].encode('utf-8')
    if old_text not in original:
        sys.exit('{} does not hold {!r}'.format(edit, change_parts[2]))


def change_before(number):
    if change_parts[0] == 'touch':
        os.utime(edit, None)
        return 'after touching ' + os.path.basename(edit)
    with open(edit, 'rb') as edited:
        text = edited.read()
    if number % 2 == 0:
        text = text.replace(old_text, new_text, 1)
    else:
        text = text.replace(new_text, old_text, 1)
    with open(edit, 'wb') as edited:
        edited.write(text)
    return 'after editing ' + os.path.basename(edit)


try:
    for number in range(1, runs + 1):
        after = ''
        if number > 1 and change_parts:
            after = ' ' + change_before(number)
        root, result = one_run(number)
        peaks = result['peaks']
        print('run {}{}: first output {} ({}), program running {}, compiler ended {}'.format(
            number, after, seconds(result['first_line']), result['first_line_text'], seconds(result['program_at']),
            seconds(result['compiler_end'])))
        print('  peak private: compiler {:.0f} MB, server {:.0f} MB, program {:.0f} MB'.format(
            peaks['compiler'] / megabyte, peaks['server'] / megabyte, peaks['program'] / megabyte))
        for line, took, answer in result['lines']:
            print('  typed {!r}: answered in {:.2f} s: {}'.format(line, took, answer))
        if result['stopped']:
            print('  ' + result['stopped'] + '; the compiler wrote ' + result['errors_path'])
        sys.stdout.flush()
finally:
    if root is not None:
        stop_all(root)
    if original is not None:
        with open(edit, 'wb') as edited:
            edited.write(original)
