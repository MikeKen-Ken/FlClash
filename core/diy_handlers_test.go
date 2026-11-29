package core

import (
	"testing"

	"github.com/metacubex/mihomo/adapter"
	"github.com/metacubex/mihomo/adapter/outbound"
	"github.com/metacubex/mihomo/adapter/outboundgroup"
	"github.com/metacubex/mihomo/adapter/provider"
	C "github.com/metacubex/mihomo/constant"
	P "github.com/metacubex/mihomo/constant/provider"
	"github.com/metacubex/mihomo/networkrecovery"
	"github.com/metacubex/mihomo/tunnel"
)

func TestDiyChangeProxyForceAndUnpin(t *testing.T) {
	a := adapter.NewProxy(outbound.NewDirectWithOption(outbound.DirectOption{Name: "alpha"}))
	b := adapter.NewProxy(outbound.NewDirectWithOption(outbound.DirectOption{Name: "beta"}))
	compat := adapter.NewProxy(outbound.NewDirectWithOption(outbound.DirectOption{Name: "COMPATIBLE"}))
	members := []C.Proxy{a, b}
	pd, err := provider.NewCompatibleProvider("fb", members, provider.NewHealthCheck(members, "", 0, 0, true, nil))
	if err != nil {
		t.Fatalf("NewCompatibleProvider: %v", err)
	}
	fb, err := outboundgroup.NewFallback(
		outboundgroup.GroupCommonOption{Name: "fb", Type: "fallback", URL: "https://example.com"},
		outboundgroup.FallbackOption{},
		compat,
		[]P.ProxyProvider{pd},
	)
	if err != nil {
		t.Fatalf("NewFallback: %v", err)
	}
	tunnel.UpdateProxies(map[string]C.Proxy{"fb": adapter.NewProxy(fb), "alpha": a, "beta": b}, nil)
	t.Cleanup(func() { tunnel.UpdateProxies(nil, nil) })

	res := handleChangeProxy(&ChangeProxyParams{GroupName: "fb", ProxyName: "beta", Force: true})
	if res.Message != "" {
		t.Fatalf("force select failed: %s", res.Message)
	}
	if !fb.NowIsManual() || fb.Now() != "beta" {
		t.Fatalf("expected manual pin on beta, got manual=%v now=%s", fb.NowIsManual(), fb.Now())
	}

	res = handleChangeProxy(&ChangeProxyParams{GroupName: "fb", ProxyName: ""})
	if res.Message != "" {
		t.Fatalf("unpin failed: %s", res.Message)
	}
	if fb.NowIsManual() {
		t.Fatal("expected pin cleared after empty proxy-name")
	}
}

func TestDiyGroupReorder(t *testing.T) {
	a := adapter.NewProxy(outbound.NewDirectWithOption(outbound.DirectOption{Name: "alpha"}))
	b := adapter.NewProxy(outbound.NewDirectWithOption(outbound.DirectOption{Name: "beta"}))
	compat := adapter.NewProxy(outbound.NewDirectWithOption(outbound.DirectOption{Name: "COMPATIBLE"}))
	members := []C.Proxy{a, b}
	pd, err := provider.NewCompatibleProvider("auto", members, provider.NewHealthCheck(members, "", 0, 0, true, nil))
	if err != nil {
		t.Fatalf("NewCompatibleProvider: %v", err)
	}
	ut, err := outboundgroup.NewURLTest(
		outboundgroup.GroupCommonOption{Name: "auto", Type: "url-test", URL: "https://example.com"},
		outboundgroup.URLTestOption{},
		compat,
		[]P.ProxyProvider{pd},
	)
	if err != nil {
		t.Fatalf("NewURLTest: %v", err)
	}
	tunnel.UpdateProxies(map[string]C.Proxy{"auto": adapter.NewProxy(ut), "alpha": a, "beta": b}, nil)
	t.Cleanup(func() { tunnel.UpdateProxies(nil, nil) })

	if err := handleGroupReorder(GroupReorderParams{GroupName: "auto", Proxies: []string{"beta", "alpha"}}); err != nil {
		t.Fatalf("handleGroupReorder: %v", err)
	}
	got := ut.Proxies()
	if len(got) != 2 || got[0].Name() != "beta" || got[1].Name() != "alpha" {
		t.Fatalf("unexpected order after reorder: %v", got)
	}
}

func TestDiyRulesApplyOnlyAndNetworkRPCs(t *testing.T) {
	payload := "mode: rule\nclash-for-android:\n  lan-max-devices: 3\n  lan-over-limit-action: reject\nrules:\n  - MATCH,REJECT\n"
	if err := handleRulesApplyOnly(RulesApplyOnlyParams{Payload: payload}); err != nil {
		t.Fatalf("handleRulesApplyOnly: %v", err)
	}
	rules := tunnel.Rules()
	if len(rules) != 1 || rules[0].Adapter() != "REJECT" {
		t.Fatalf("expected single REJECT rule, got %v", rules)
	}
	if got := tunnel.LanMaxDevices(); got != 3 {
		t.Fatalf("expected LanMaxDevices=3, got %d", got)
	}
	tunnel.SetLanDeviceLimit(0, "reject")

	report := handleNetworkRecover(networkrecovery.Request{Kind: networkrecovery.KindDNSChanged, Reason: "test"})
	if report.Action != "dns-reset" {
		t.Fatalf("unexpected recovery action: %s", report.Action)
	}
	status := handleNetworkStatus()
	if status.Sequence == 0 {
		t.Fatal("expected non-zero network status sequence")
	}
	metrics := handleNetworkDiagnostics()
	if metrics.ObservedAt.IsZero() {
		t.Fatal("expected non-zero diagnostics observedAt")
	}
}
