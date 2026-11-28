package main

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"flag"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"time"
)

// Convert only the player's installed movies. Generated media stays in the
// per-user cache; no game assets are part of the engine deployment.
func runPrepareMedia(ctx context.Context, args []string) error {
	f := flag.NewFlagSet("prepare-media", flag.ContinueOnError)
	data := f.String("data-dir", "", "validated installed data directory")
	cache := f.String("cache-dir", "", "per-user generated-media directory")
	clip := f.String("clip", "", "presentation clip")
	if err := f.Parse(args); err != nil {
		return err
	}
	names := map[string]string{"human_intro": "human_briefing", "orc_intro": "orc_briefing", "logocentered_intro": "logocentered", "opening_story": "intro"}
	movie, ok := names[*clip]
	if !ok || *data == "" || *cache == "" {
		return errors.New("invalid media preparation request")
	}
	source := filepath.Join(*data, "..", "movies", movie+".webm")
	sourceBytes, err := os.ReadFile(source)
	if err != nil {
		return fmt.Errorf("read installed movie: %w", err)
	}
	hash := sha256.Sum256(sourceBytes)
	fingerprint := "media-v2:" + hex.EncodeToString(hash[:])
	if err = os.MkdirAll(*cache, 0700); err != nil {
		return err
	}
	target := filepath.Join(*cache, *clip)
	stamp, _ := os.ReadFile(target + ".source")
	ready := func(path string) bool { s, e := os.Stat(path); return e == nil && s.Size() > 0 }
	audio := *clip == "opening_story" || *clip == "logocentered_intro"
	streamed := *clip == "opening_story"
	if streamed {
		_ = os.Remove(target + ".tmp.webp")
	}
	if string(stamp) == fingerprint && (streamed || ready(target+".webp")) && (!audio || ready(target+".opus")) {
		return nil
	}
	executable, err := os.Executable()
	if err != nil {
		return err
	}
	decoder := filepath.Join(filepath.Dir(executable), "ffmpeg.exe")
	if !ready(decoder) {
		return errors.New("campaign media decoder ffmpeg.exe is missing")
	}
	convert := func(ext string, options ...string) error {
		temporary := target + ".tmp" + ext
		defer os.Remove(temporary)
		commandArgs := []string{"-nostdin", "-y", "-hide_banner", "-loglevel", "error", "-i", source}
		commandArgs = append(commandArgs, options...)
		commandArgs = append(commandArgs, temporary)
		deadline, cancel := context.WithTimeout(ctx, 5*time.Minute)
		defer cancel()
		cmd := exec.CommandContext(deadline, decoder, commandArgs...)
		hideChildWindow(cmd)
		var output bytes.Buffer
		cmd.Stdout, cmd.Stderr = &output, &output
		if e := cmd.Start(); e != nil {
			return e
		}
		release, e := ownChildProcess(cmd)
		if e != nil {
			_ = cmd.Process.Kill()
			_ = cmd.Wait()
			return e
		}
		defer release()
		if e := cmd.Wait(); e != nil {
			_ = os.WriteFile(target+".error.log", output.Bytes(), 0600)
			return fmt.Errorf("prepare %s: %w: %s", *clip, e, output.String())
		}
		// Windows rename cannot replace an existing file. The source stamp is
		// written last so interruption causes a retry rather than a partial hit.
		if e := os.Remove(target + ext); e != nil && !os.IsNotExist(e) {
			return e
		}
		return os.Rename(temporary, target+ext)
	}
	filter := "fps=10,scale=1280:798:flags=lanczos,pad=1280:800:0:1"
	lossless, quality := "1", "100"
	if *clip == "opening_story" {
		filter = "fps=30000/1001,scale=1280:720:flags=lanczos"
		lossless, quality = "0", "92"
	}
	if *clip == "logocentered_intro" {
		filter = "fps=30000/1001,scale=1280:798:flags=lanczos,pad=1280:800:0:1"
	}
	if !streamed {
		if err = convert(".webp", "-an", "-vf", filter, "-c:v", "libwebp_anim", "-compression_level", "0", "-lossless", lossless, "-quality", quality, "-loop", "1"); err != nil {
			return err
		}
	}
	if audio {
		if err = convert(".opus", "-vn", "-c:a", "copy"); err != nil {
			return err
		}
	}
	return os.WriteFile(target+".source", []byte(fingerprint), 0600)
}

func runStreamMedia(ctx context.Context, args []string) error {
	f := flag.NewFlagSet("stream-media", flag.ContinueOnError)
	data := f.String("data-dir", "", "validated installation data directory")
	if err := f.Parse(args); err != nil {
		return err
	}
	if *data == "" {
		return errors.New("missing installation")
	}
	exe, err := os.Executable()
	if err != nil {
		return err
	}
	source := filepath.Join(*data, "..", "movies", "intro.webm")
	cmd := exec.CommandContext(ctx, filepath.Join(filepath.Dir(exe), "ffmpeg.exe"), "-nostdin", "-hide_banner", "-loglevel", "error", "-threads", "2", "-i", source, "-an", "-vf", "scale=1280:720:flags=bilinear", "-pix_fmt", "rgba", "-f", "rawvideo", "pipe:1")
	hideChildWindow(cmd)
	cmd.Stdout = os.Stdout
	cmd.Stderr = os.Stderr
	if err = cmd.Start(); err != nil {
		return err
	}
	release, err := ownChildProcess(cmd)
	if err != nil {
		_ = cmd.Process.Kill()
		_ = cmd.Wait()
		return err
	}
	defer release()
	return cmd.Wait()
}
