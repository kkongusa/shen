extends SceneTree

const INTERVAL_SECONDS := 5.0
const THREAD_SAMPLE_INTERVAL_USEC := 15000000
const STALL_THRESHOLD_USEC := 10000000
const TAIL_BYTES := 16384

var log: FileAccess
var trace_path := ""
var job_path := ""
var worker_pid := -1
var parent_pid := -1
var last_trace_size := -1
var last_change_usec := 0
var last_thread_sample_usec := 0
var started_usec := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 5:
		printerr("Offline watchdog requires log, trace, job and process IDs.")
		quit(1)
		return
	trace_path = args[1]
	job_path = args[2]
	worker_pid = int(args[3])
	parent_pid = int(args[4])
	log = FileAccess.open(args[0], FileAccess.READ_WRITE)
	if log == null:
		printerr("Cannot open watchdog log: ", error_string(FileAccess.get_open_error()))
		quit(1)
		return
	log.seek_end()
	started_usec = Time.get_ticks_usec()
	last_change_usec = started_usec
	if not _write({"event": "watchdog_start", "worker_pid": worker_pid, "parent_pid": parent_pid}):
		quit(1)
		return
	while FileAccess.file_exists(job_path) and DirAccess.dir_exists_absolute("/proc/%d" % parent_pid):
		if not _sample():
			quit(1)
			return
		await create_timer(INTERVAL_SECONDS).timeout
	var reason := "job_removed" if not FileAccess.file_exists(job_path) else "parent_exited"
	var ok := _write({"event": "watchdog_finish", "reason": reason})
	log.close()
	quit(0 if ok else 1)


func _sample() -> bool:
	var now := Time.get_ticks_usec()
	var entry := {"event": "heartbeat", "worker_pid": worker_pid}
	var job: Variant = JSON.parse_string(FileAccess.get_file_as_string(job_path))
	var paused: bool = job is Dictionary and FileAccess.file_exists(job.get("pause", ""))
	entry["paused"] = paused
	if paused:
		last_change_usec = now
	var trace := FileAccess.open(trace_path, FileAccess.READ)
	if trace == null:
		entry["trace_error"] = error_string(FileAccess.get_open_error())
	else:
		var length := trace.get_length()
		if length != last_trace_size:
			last_trace_size = length
			last_change_usec = now
		entry["trace_bytes"] = length
		entry["trace_idle_ms"] = float(now - last_change_usec) / 1000.0
		trace.seek(maxi(0, length - TAIL_BYTES))
		var tail := trace.get_buffer(mini(length, TAIL_BYTES)).get_string_from_utf8()
		var lines := tail.split("\n")
		if lines.size() >= 2:
			var last: Variant = JSON.parse_string(lines[lines.size() - 2])
			if typeof(last) == TYPE_DICTIONARY:
				entry["last_worker_event"] = last
			else:
				entry["trace_error"] = "Could not parse the last complete trace entry."
		trace.close()
	if now - last_change_usec >= STALL_THRESHOLD_USEC and now - last_thread_sample_usec >= THREAD_SAMPLE_INTERVAL_USEC:
		var output := []
		var arguments := PackedStringArray([
			"-L", "-p", str(worker_pid), "-p", str(parent_pid),
		])
		var last_event: Dictionary = entry.get("last_worker_event", {})
		var encoder_pid := int(last_event.get("encoder_pid", -1))
		if encoder_pid > 0:
			arguments.append_array(PackedStringArray(["-p", str(encoder_pid)]))
		arguments.append_array(PackedStringArray(["-o", "pid,tid,stat,pcpu,time,wchan:32,rss,vsz,comm"]))
		var code := OS.execute("ps", arguments, output, true)
		entry["process_snapshot_exit_code"] = code
		entry["encoder_pid"] = encoder_pid
		entry["process_snapshot"] = "\n".join(output)
		last_thread_sample_usec = now
	return _write(entry)


func _write(entry: Dictionary) -> bool:
	entry["time"] = Time.get_datetime_string_from_system()
	entry["elapsed_ms"] = float(Time.get_ticks_usec() - started_usec) / 1000.0
	var line := JSON.stringify(entry) + "\n"
	var position := log.get_position()
	log.store_string(line)
	log.flush()
	if log.get_error() != OK or log.get_position() != position + line.to_utf8_buffer().size():
		printerr("Cannot write watchdog log.")
		return false
	return true
