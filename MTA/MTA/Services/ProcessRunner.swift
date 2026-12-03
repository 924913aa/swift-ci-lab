import Foundation
import Darwin

struct ProcessOutput {
    let stdout: String
    let stderr: String
    let exitCode: Int32

    var combined: String {
        let out = stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        let err = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        if out.isEmpty { return err }
        if err.isEmpty { return out }
        return out + "\n" + err
    }
}

enum ProcessRunner {
    /// iOS 上 NSTask 属私有 API，统一走 posix_spawn。
    static func run(
        executable: String,
        arguments: [String] = [],
        environment: [String: String] = [:],
        extraEnvironment: [String: String] = [:]
    ) -> ProcessOutput {
        guard FileManager.default.isExecutableFile(atPath: executable) else {
            return ProcessOutput(stdout: "", stderr: "不可执行: \(executable)", exitCode: -1)
        }

        var outPipe: [Int32] = [0, 0]
        var errPipe: [Int32] = [0, 0]
        guard pipe(&outPipe) == 0, pipe(&errPipe) == 0 else {
            return ProcessOutput(stdout: "", stderr: "pipe 创建失败", exitCode: -1)
        }

        // Xcode 26+ 把 posix_spawn_file_actions_t 导入为不透明指针，必须用可选指针声明。
        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        guard actions != nil else {
            close(outPipe[0]); close(outPipe[1])
            close(errPipe[0]); close(errPipe[1])
            return ProcessOutput(stdout: "", stderr: "posix_spawn_file_actions_init 失败", exitCode: -1)
        }
        posix_spawn_file_actions_adddup2(&actions, outPipe[1], STDOUT_FILENO)
        posix_spawn_file_actions_adddup2(&actions, errPipe[1], STDERR_FILENO)
        posix_spawn_file_actions_addclose(&actions, outPipe[0])
        posix_spawn_file_actions_addclose(&actions, errPipe[0])

        var argv: [UnsafeMutablePointer<CChar>?] = [strdup(executable)]
        for argument in arguments { argv.append(strdup(argument)) }
        argv.append(nil)

        var merged = ProcessInfo.processInfo.environment
        environment.forEach { merged[$0.key] = $0.value }
        extraEnvironment.forEach { merged[$0.key] = $0.value }
        var envp: [UnsafeMutablePointer<CChar>?] = []
        for (key, value) in merged { envp.append(strdup("\(key)=\(value)")) }
        envp.append(nil)

        var pid: pid_t = 0
        let result = posix_spawn(&pid, executable, &actions, nil, &argv, &envp)

        posix_spawn_file_actions_destroy(&actions)
        close(outPipe[1])
        close(errPipe[1])

        guard result == 0 else {
            close(outPipe[0])
            close(errPipe[0])
            return ProcessOutput(stdout: "", stderr: "posix_spawn 失败: \(result)", exitCode: result)
        }

        let stdoutText = readAll(fd: outPipe[0])
        let stderrText = readAll(fd: errPipe[0])
        close(outPipe[0])
        close(errPipe[0])

        var status: Int32 = 0
        waitpid(pid, &status, 0)
        let exitCode = (status & 0x7F) == 0 ? (status >> 8) & 0xFF : -1

        return ProcessOutput(stdout: stdoutText, stderr: stderrText, exitCode: exitCode)
    }

    private static func readAll(fd: Int32) -> String {
        var output = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            let count = read(fd, &buffer, buffer.count)
            if count <= 0 { break }
            output.append(contentsOf: buffer[0..<count])
        }
        return String(data: output, encoding: .utf8) ?? ""
    }
}

struct ProbeResult {
    let output: String
    let matched: Bool
    let exitCode: Int32
}

enum ProbeRunner {
    static func probe(
        runtimeRoot: URL,
        spec: ProbeSpec,
        environment: [String: String]
    ) -> ProbeResult {
        guard let executable = spec.executable else {
            return ProbeResult(output: "manifest 未声明 probe.executable", matched: false, exitCode: -1)
        }
        let path = runtimeRoot.appendingPathComponent(executable).path
        let args = spec.arguments ?? []

        var env = environment
        env["PATH"] = environment["PATH"] ?? "\(runtimeRoot.appendingPathComponent("bin").path):/usr/bin:/bin"
        env["RUNTIME_ROOT"] = runtimeRoot.path

        let output = ProcessRunner.run(executable: path, arguments: args, environment: env)
        let combined = output.combined

        var matched = output.exitCode == 0
        if let expected = spec.contains, !expected.isEmpty {
            matched = combined.contains(expected)
        }
        return ProbeResult(output: combined.isEmpty ? "(无输出)" : combined, matched: matched, exitCode: output.exitCode)
    }
}
