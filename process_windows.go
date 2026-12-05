package main

import "os"

// The Windows installer must set the data directory's ACL, which is inherited
// by new files. File modes on their own do not provide Windows ACL isolation.
func restrictNewFiles() {}

func restartProcess(executable string, args, environment []string) error {
	process, err := os.StartProcess(executable, args, &os.ProcAttr{
		Env: environment, Files: []*os.File{os.Stdin, os.Stdout, os.Stderr},
	})
	if err != nil {
		return err
	}
	return process.Release()
}
