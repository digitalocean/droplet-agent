// SPDX-License-Identifier: Apache-2.0

package watcher

import (
	"errors"
	"io"
	"net/http"
	"reflect"
	"strings"
	"testing"
	"testing/synctest"
	"time"

	"github.com/digitalocean/droplet-agent/internal/metadata"
)

type roundTripFunc func(req *http.Request) (*http.Response, error)

func (f roundTripFunc) RoundTrip(req *http.Request) (*http.Response, error) {
	return f(req)
}

func Test_metadataFetcherImpl_fetchMetadata(t *testing.T) {
	tests := []struct {
		name       string
		statusCode int
		body       string
		want       *metadata.Metadata
		wantErr    error
	}{
		{
			"successful response",
			http.StatusOK,
			`{"droplet_id":123,"public_keys":["key1"]}`,
			&metadata.Metadata{DropletID: 123, PublicKeys: []string{"key1"}},
			nil,
		},
		{
			"error status with a json body",
			http.StatusInternalServerError,
			`{"message":"internal error"}`,
			nil,
			ErrFetchMetadataFailed,
		},
		{
			"invalid json",
			http.StatusOK,
			"not json",
			nil,
			ErrFetchMetadataFailed,
		},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			m := &metadataFetcherImpl{client: &http.Client{
				Transport: roundTripFunc(func(_ *http.Request) (*http.Response, error) {
					return &http.Response{
						StatusCode: tt.statusCode,
						Body:       io.NopCloser(strings.NewReader(tt.body)),
					}, nil
				}),
			}}
			got, err := m.fetchMetadata()
			if !errors.Is(err, tt.wantErr) {
				t.Fatalf("fetchMetadata() error = %v, wantErr %v", err, tt.wantErr)
			}
			if !reflect.DeepEqual(got, tt.want) {
				t.Errorf("fetchMetadata() got = %+v, want %+v", got, tt.want)
			}
		})
	}
}

func Test_metadataFetcherImpl_fetchMetadata_timeout(t *testing.T) {
	// synctest uses a fake clock, so this does not wait for the real timeout
	synctest.Test(t, func(t *testing.T) {
		m := newMetadataFetcher().(*metadataFetcherImpl)
		m.client.Transport = roundTripFunc(func(req *http.Request) (*http.Response, error) {
			// never respond, only return once the request is canceled
			<-req.Context().Done()
			return nil, req.Context().Err()
		})
		start := time.Now()
		if _, err := m.fetchMetadata(); !errors.Is(err, ErrFetchMetadataFailed) {
			t.Errorf("fetchMetadata() error = %v, wantErr %v", err, ErrFetchMetadataFailed)
		}
		if elapsed := time.Since(start); elapsed != metadataFetchTimeout {
			t.Errorf("fetchMetadata() returned after %v, want %v", elapsed, metadataFetchTimeout)
		}
	})
}
