# Hot Cell

Image variants run in the `hotcell` Kamal accessory, built from `hotcell/` and pushed as `ghcr.io/miharekar/visualizer-hotcell:latest`. App deploys never touch it. In development `bin/dev` runs it as the `cell` process; restart that after changing `hotcell/`.

## Rebuild and reboot

Needed after changing `hotcell/` or `.ruby-version`, after bumping Hot Cell gems, and periodically for libvips and Ubuntu security patches. Changing only the accessory's settings in `config/deploy.yml` needs just the reboot.

These commands change production. Agents run them only when explicitly asked.

```bash
docker buildx build --pull --no-cache --platform linux/amd64,linux/arm64 --build-arg RUBY_VERSION=$(cat .ruby-version) -t ghcr.io/miharekar/visualizer-hotcell:latest --push hotcell
bundle exec kamal accessory reboot hotcell   # pulls :latest and replaces the container; image calls fail for a few seconds
bundle exec kamal accessory details hotcell  # expect "(healthy)" on hvapp and hvapp2
```

Keep `--pull --no-cache`: it takes the newest Ruby base image and reruns `apt-get upgrade`. A cached build ships the old libvips.

## Bump Hot Cell

The app and the cell must run the same version. Dependabot only watches the root `Gemfile`, so never ship its `hotcell-client` bump without the cell side.

1. Set one version for `hotcell-client` in `Gemfile`, and for `hotcell-server` and `activestorage-hotcell-server` in `hotcell/Gemfile`.
2. Run `bundle install` and `BUNDLE_GEMFILE=hotcell/Gemfile bundle install`.
3. Build and push the cell image.
4. Push to `main`, then reboot the cell as soon as the CI deploy finishes. Until both sides match, a protocol change fails calls with transient `protocol` errors.

## Update the cell's other gems

For ruby-vips, image_processing and ffi, run `BUNDLE_GEMFILE=hotcell/Gemfile bundle update --all`, then rebuild and reboot. If that also moves a Hot Cell gem, follow the bump steps above.

## Image size limits

libvips decodes images in memory (`VIPS_DISC_THRESHOLD` in `hotcell/config.rb`), because its default temp file for images over 100 MB decoded can't fit under the cell's `file_size`. A worker fits about 460 MB decoded (11000×11000 RGBA). Bigger images fail permanently and `ProcessImageJob` purges them.

## Upgrade to Rails 8.2

1. Replace `hotcell-client` with `activestorage-hotcell-client` (same version).
2. Delete `HotCellImageTransformer` from `config/initializers/hotcell.rb` and the `hotcell.variant_transformer` initializer from `config/application.rb`.
3. Set `config.active_storage.variant_processor = ActiveStorage::HotCell::Client::Transformers::Image::Vips` instead of `:disabled`.
