// SPDX-License-Identifier: Apache-2.0

package watcher

import (
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"time"

	"github.com/digitalocean/droplet-agent/internal/metadata"
)

// metadataFetchTimeout is how long a single metadata request may take
const metadataFetchTimeout = 10 * time.Second

type metadataFetcher interface {
	fetchMetadata() (*metadata.Metadata, error)
}

func newMetadataFetcher() metadataFetcher {
	return &metadataFetcherImpl{client: &http.Client{Timeout: metadataFetchTimeout}}
}

type metadataFetcherImpl struct {
	client *http.Client
}

func (m *metadataFetcherImpl) fetchMetadata() (*metadata.Metadata, error) {
	metadataURL := fmt.Sprintf("%s/v1.json", metadata.BaseURL)
	metaResp, err := m.client.Get(metadataURL)
	if err != nil {
		return nil, fmt.Errorf("%w:%v", ErrFetchMetadataFailed, err)
	}
	defer func() {
		_ = metaResp.Body.Close()
	}()

	if metaResp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("%w: metadata returned status code: %d", ErrFetchMetadataFailed, metaResp.StatusCode)
	}

	metadataRaw, err := io.ReadAll(metaResp.Body)
	if err != nil {
		return nil, fmt.Errorf("%w:%v", ErrFetchMetadataFailed, err)
	}
	ret := &metadata.Metadata{}
	if err := json.Unmarshal(metadataRaw, ret); err != nil {
		return nil, fmt.Errorf("%w:%v", ErrFetchMetadataFailed, err)
	}
	return ret, nil
}
