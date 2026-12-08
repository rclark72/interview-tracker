web: bin/rails server -p ${PORT:-3000}
redis: redis-server --port ${REDIS_PORT:-6379} --save "" --appendonly no
sidekiq: until redis-cli -p ${REDIS_PORT:-6379} ping >/dev/null 2>&1; do sleep 0.2; done; bundle exec sidekiq
