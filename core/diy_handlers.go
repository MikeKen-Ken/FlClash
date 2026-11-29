package core

import (
	"fmt"
	"path/filepath"

	"github.com/metacubex/mihomo/config"
	C "github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/hub/executor"
	"github.com/metacubex/mihomo/networkrecovery"
	"github.com/metacubex/mihomo/tunnel"
)

type cachedProxyReorderAble interface {
	ReorderCachedProxies([]string)
}

func handleGroupReorder(params GroupReorderParams) error {
	if len(params.Proxies) <= 1 {
		return nil
	}
	group := lookupProxy(params.GroupName)
	if group == nil {
		return errGroupNotFound
	}
	if group.Type() != C.URLTest && group.Type() != C.Fallback {
		return errGroupInvalidType
	}
	reorder, ok := adapterAs[cachedProxyReorderAble](group)
	if !ok {
		return fmt.Errorf("ReorderCachedProxies not available on %s", params.GroupName)
	}
	reorder.ReorderCachedProxies(params.Proxies)
	return nil
}

func handleRulesApplyOnly(params RulesApplyOnlyParams) error {
	var (
		cfg *config.Config
		err error
	)
	if params.Payload != "" {
		cfg, err = executor.ParseWithBytes([]byte(params.Payload))
	} else {
		path := params.Path
		if path == "" {
			path = C.Path.Config()
		} else {
			if !filepath.IsAbs(path) {
				return fmt.Errorf("path is not an absolute path")
			}
			if !C.Path.IsSafePath(path) {
				return C.Path.ErrNotSafePath(path)
			}
		}
		cfg, err = executor.ParseWithPath(path)
	}
	if err != nil {
		return err
	}
	executor.ApplyRulesOnly(cfg)
	if cfg.General != nil {
		tunnel.SetLanDeviceLimit(cfg.General.LanMaxDevices, cfg.General.LanOverLimitAction)
	}
	return nil
}

func handleNetworkStatus() networkrecovery.Report {
	return networkrecovery.Status()
}

func handleNetworkDiagnostics() networkrecovery.Metrics {
	return networkrecovery.Diagnostics()
}

func handleNetworkRecover(request networkrecovery.Request) networkrecovery.Report {
	return networkrecovery.Recover(request)
}
