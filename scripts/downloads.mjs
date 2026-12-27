// Shows how often each published file was downloaded, as counted by GitHub.
const REPOSITORY = 'rocketbean/wificheck-downloads';

const releases = [];
for (let page = 1; ; page++) {
  const answer = await fetch(`https://api.github.com/repos/${REPOSITORY}/releases?per_page=100&page=${page}`, {
    headers: { accept: 'application/vnd.github+json', 'user-agent': 'wificheck' },
  });
  if (!answer.ok) {
    console.error(answer.status === 404 ? `${REPOSITORY} doesn't exist or isn't public yet.` : `GitHub answered ${answer.status}. Try again later.`);
    process.exit(1);
  }
  const found = await answer.json();
  releases.push(...found.filter((release) => !release.draft));
  if (found.length < 100) break;
}
if (!releases.length) console.log('Nothing is published yet.');

let total = 0;
for (const { tag_name: version, assets } of releases) {
  console.log(`\n${version}`);
  for (const { name, download_count: count } of assets) {
    // The app reads latest.json to look for updates, so that isn't someone downloading it
    if (name === 'latest.json') {
      console.log(`  ${String(count).padStart(7)}  update checks`);
    } else if (name !== 'SHA256SUMS.txt') {
      console.log(`  ${String(count).padStart(7)}  ${name}`);
      total += count;
    }
  }
}
if (releases.length) console.log(`\n${total} downloads in all`);
