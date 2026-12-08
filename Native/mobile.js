'use strict';
const byId = id => document.getElementById(id);
const format = bytes => (bytes / 1e6).toFixed(1) + ' MB';
const queue = [];
let busy = false;

function item(name) {
    const row = document.createElement('li');
    const label = document.createElement('strong');
    label.textContent = name;
    row.append(label);
    byId('files').append(row);
    return row;
}
function enqueue(file) {
    const row = item(file.name);
    const note = document.createElement('small');
    row.append(note);
    if (file.size > 100000000) {
        note.textContent = 'Too large (100 MB maximum).';
        return;
    }
    const bar = document.createElement('progress');
    bar.max = file.size || 1;
    bar.value = 0;
    const action = document.createElement('button');
    action.type = 'button';
    row.append(bar, action);
    function schedule() {
        note.textContent = 'Queued';
        action.textContent = 'Cancel';
        const job = {file, note, bar, action, schedule};
        action.onclick = () => {
            const index = queue.indexOf(job);
            if (index >= 0) queue.splice(index, 1);
            retry(job, 'Cancelled');
        };
        queue.push(job);
        pump();
    }
    schedule();
}
function retry(job, text) {
    job.note.textContent = text;
    job.action.textContent = 'Retry';
    job.action.onclick = job.schedule;
}
function pump() {
    if (busy || !queue.length) return;
    busy = true;
    const job = queue.shift();
    const xhr = new XMLHttpRequest();
    xhr.open('POST', 'upload');
    xhr.setRequestHeader('X-Filename', encodeURIComponent(job.file.name));
    xhr.setRequestHeader('Content-Type', 'application/octet-stream');
    job.bar.value = 0;
    job.note.textContent = 'Sending…';
    xhr.upload.onprogress = e => {
        job.bar.value = e.loaded;
        job.note.textContent = format(e.loaded) + ' / ' + format(job.file.size);
    };
    job.action.onclick = () => xhr.abort();
    xhr.onload = () => {
        if (xhr.status === 201) {
            job.bar.value = job.bar.max;
            job.note.textContent = 'Received by computer';
            job.action.remove();
        } else retry(job, 'Transfer failed (' + xhr.status + '). ' + xhr.responseText.slice(0,120));
    };
    xhr.onerror = () => retry(job, 'Connection lost. Check the computer before retrying.');
    xhr.onabort = () => retry(job, 'Cancelled');
    xhr.onloadend = () => { busy = false; pump(); };
    xhr.send(job.file);
}
async function start() {
    const response = await fetch('items', {cache:'no-store'});
    if (!response.ok) throw Error();
    const [mode,...rows] = (await response.text()).trimEnd().split('\n');
    if (mode === 'receive') {
        byId('title').textContent = 'Send to computer';
        byId('receive').hidden = false;
        byId('picker').onchange = e => {
            for (const f of e.target.files) enqueue(f);
            e.target.value = '';
        };
    } else if (mode === 'send') {
        byId('title').textContent = 'Download files';
        for (const line of rows) {
            const [index,bytes,encoded] = line.split('\t');
            const name = decodeURIComponent(encoded);
            const li = document.createElement('li');
            const link = document.createElement('a');
            link.download = name;
            link.href = 'files/' + index;
            link.textContent = name;
            li.append(link, document.createTextNode(format(Number(bytes))));
            byId('files').append(li);
        }
    } else throw Error();
}
start().catch(() => { byId('title').textContent = 'Session unavailable'; });
